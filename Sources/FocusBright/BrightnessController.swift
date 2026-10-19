import AppKit
import ApplicationServices
import FocusBrightCore

/// 把亮度键转给焦点所在的屏幕。
/// 焦点在 MacBook 自带屏时不拦截，交给系统处理（保留系统自己的亮度提示）。
final class BrightnessController {
    enum Status {
        case running
        case paused
        case needsPermission
        case unavailable
    }

    var statusDidChange: ((Status) -> Void)?

    private let keyTap = BrightnessKeyTap()
    private let queue = DispatchQueue(label: "dev.petterp.FocusBright.brightness")
    /// 刚设过的值。连按时直接从这里接着算，不依赖读回来的值是否已经更新。只在 queue 上访问。
    private var recent: [CGDirectDisplayID: (value: Float, at: Date)] = [:]
    private static let recentWindow: TimeInterval = 1.5
    private var permissionTimer: Timer?
    /// 每块不支持的屏只记一次日志。
    private var loggedUnsupported: Set<CGDirectDisplayID> = []

    private(set) var status: Status = .needsPermission {
        didSet { if status != oldValue { statusDidChange?(status) } }
    }

    var isPaused: Bool { Settings.shared.paused }
    var followMode: FollowMode { Settings.shared.followMode }

    func start() {
        keyTap.handler = { [weak self] key, flags in
            self?.handleKey(key, flags: flags) ?? false
        }
        guard DisplayBrightness.isAvailable else {
            RuntimeLog.shared.write("DisplayServices unavailable")
            status = .unavailable
            return
        }
        if !startTap(promptIfNeeded: true) {
            // 授权后不用重启：轮询到有权限就自己启动。
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
                guard let self else { return timer.invalidate() }
                if self.startTap(promptIfNeeded: false) { timer.invalidate() }
            }
        }
    }

    func stop() {
        permissionTimer?.invalidate()
        keyTap.stop()
    }

    func setPaused(_ paused: Bool) {
        Settings.shared.paused = paused
        RuntimeLog.shared.write(paused ? "paused" : "resumed")
        if keyTap.isRunning { status = paused ? .paused : .running }
    }

    func setFollowMode(_ mode: FollowMode) {
        Settings.shared.followMode = mode
        RuntimeLog.shared.write("follow mode: \(mode.rawValue)")
    }

    /// 菜单里的滑条直接设某块屏的亮度。
    func setBrightness(_ value: Float, for id: CGDirectDisplayID) {
        queue.async {
            DisplayBrightness.set(id, value)
            self.recent[id] = (value, Date())
        }
    }

    func brightness(for id: CGDirectDisplayID) -> Float? {
        queue.sync { currentBrightness(id) }
    }

    /// 当前按亮度键会调哪块屏。
    func targetDisplay() -> DisplayInfo? {
        let displays = Displays.active()
        let window = followMode == .focusedWindow ? FocusLocator.frontmostWindowFrame() : nil
        let id = DisplayPicker.pick(
            mode: followMode,
            focusedWindow: window,
            mouse: FocusLocator.mouseLocation(),
            displays: displays.map(\.displayFrame)
        )
        return displays.first { $0.id == id }
    }

    private func startTap(promptIfNeeded: Bool) -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": promptIfNeeded] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options), keyTap.start() else {
            status = .needsPermission
            return false
        }
        RuntimeLog.shared.write("key tap started")
        status = isPaused ? .paused : .running
        return true
    }

    /// 在事件回调里（主线程）同步判断要不要接管；真正读写亮度丢到后台队列，避免卡住键盘事件。
    private func handleKey(_ key: MediaKeyEvent, flags: CGEventFlags) -> Bool {
        guard !isPaused else { return false }
        let option = flags.contains(.maskAlternate)
        let shift = flags.contains(.maskShift)
        // 单按 Option + 亮度键是系统的「打开显示器设置」，不接管。
        if option && !shift { return false }

        guard let target = targetDisplay(), !target.isBuiltin else { return false }
        guard DisplayBrightness.canChange(target.id) else {
            if loggedUnsupported.insert(target.id).inserted {
                RuntimeLog.shared.write("display \(target.id) [\(target.name)] does not support DisplayServices brightness; passing key to system")
            }
            return false
        }

        let up = key.key == .brightnessUp
        let fine = option && shift
        queue.async {
            guard let current = self.currentBrightness(target.id) else { return }
            let next = BrightnessStep.next(from: current, up: up, fine: fine)
            let ok = DisplayBrightness.set(target.id, next)
            self.recent[target.id] = (next, Date())
            RuntimeLog.shared.write("\(up ? "up" : "down")\(fine ? " fine" : "") [\(target.name)] \(Self.percent(current)) -> \(Self.percent(next))\(ok ? "" : " FAILED")")
        }
        return true
    }

    /// 只在 queue 上调用。
    private func currentBrightness(_ id: CGDirectDisplayID) -> Float? {
        if let recent = recent[id], Date().timeIntervalSince(recent.at) < Self.recentWindow {
            return recent.value
        }
        return DisplayBrightness.get(id)
    }

    static func percent(_ value: Float) -> String {
        "\(Int((value * 100).rounded()))%"
    }
}
