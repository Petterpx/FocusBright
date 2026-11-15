import AppKit
import ApplicationServices
import FocusBrightCore

/// 把亮度键转给焦点所在的屏幕。
/// 焦点在 MacBook 自带屏时不拦截，交给系统处理（保留系统自己的亮度提示）。
final class BrightnessController {
    typealias Status = BrightnessPermissionStatus

    var statusDidChange: ((Status) -> Void)?
    var displaysDidChange: (() -> Void)?
    /// 主线程快照。事件回调和菜单只读这个缓存，绝不等待 DDC 通信。
    private(set) var displayStates: [CGDirectDisplayID: DisplayBrightness.State] = [:]

    private let keyTap = BrightnessKeyTap()
    private lazy var permissionMonitor: BrightnessPermissionMonitor = {
        let monitor = BrightnessPermissionMonitor(
            isTrusted: { prompt in
                AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": prompt] as CFDictionary)
            },
            isListening: { [weak self] in self?.keyTap.isRunning == true },
            startListening: { [weak self] in
                guard let self, self.keyTap.start() else { return false }
                RuntimeLog.shared.write("key tap started")
                return true
            },
            stopListening: { [weak self] in
                self?.keyTap.stop()
                RuntimeLog.shared.write("accessibility permission lost; key tap stopped")
            }
        )
        monitor.statusDidChange = { [weak self] status in
            if status == .keyTapUnavailable { RuntimeLog.shared.write("accessibility granted, but key tap could not start") }
            self?.statusDidChange?(status)
        }
        return monitor
    }()
    private let queue = DispatchQueue(label: "dev.petterp.FocusBright.brightness")
    private let hardware = DisplayBrightness()
    /// 刚设过的值。连按时直接从这里接着算，不依赖读回来的值是否已经更新。只在 queue 上访问。
    private var recent: [CGDirectDisplayID: (value: Float, at: Date)] = [:]
    private static let recentWindow: TimeInterval = 1.5
    private var permissionTimer: Timer?
    private var displayRefreshTimer: Timer?
    private var wakeRefreshTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var generation = 0
    private var connection = BrightnessConnection()
    private var writeVersions: [CGDirectDisplayID: Int] = [:]
    private var sliderWrites: [CGDirectDisplayID: DispatchWorkItem] = [:]
    /// 每块不支持的屏只记一次日志。
    private var loggedUnsupported: Set<CGDirectDisplayID> = []

    var status: Status { permissionMonitor.status }

    var isPaused: Bool { Settings.shared.paused }
    var followMode: FollowMode { Settings.shared.followMode }

    func start() {
        keyTap.handler = { [weak self] key, flags in
            self?.handleKey(key, flags: flags) ?? false
        }
        refreshDisplays()
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.scheduleDisplayRefresh() })
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in self?.scheduleDisplayRefresh() })
        }
        refreshPermission()
        // 授权和撤销都能动态发现；只有用户主动点击授权按钮才弹系统提示。
        permissionTimer?.invalidate()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            self.refreshPermission()
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    func stop() {
        connection.invalidate()
        generation += 1
        permissionTimer?.invalidate()
        displayRefreshTimer?.invalidate()
        wakeRefreshTimer?.invalidate()
        observers.forEach(NotificationCenter.default.removeObserver)
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        workspaceObservers = []
        sliderWrites.values.forEach { $0.cancel() }
        keyTap.stop()
    }

    func setPaused(_ paused: Bool) {
        Settings.shared.paused = paused
        RuntimeLog.shared.write(paused ? "paused" : "resumed")
        refreshPermission()
    }

    func setFollowMode(_ mode: FollowMode) {
        Settings.shared.followMode = mode
        RuntimeLog.shared.write("follow mode: \(mode.rawValue)")
    }

    /// 菜单里的滑条直接设某块屏的亮度。
    func setBrightness(_ value: Float, for id: CGDirectDisplayID) {
        guard value.isFinite, displayStates[id]?.canChange == true else { return }
        let version = nextWriteVersion(id)
        let generation = generation
        let connection = connection
        sliderWrites[id]?.cancel()
        let work = DispatchWorkItem { [self] in
            guard connection.isValid else { return }
            let ok = hardware.set(id, value)
            if ok { recent[id] = (value, Date()) }
            else {
                recent.removeValue(forKey: id)
                RuntimeLog.shared.write("slider [\(id)] FAILED")
            }
            publishStates(generation: generation, display: id, writeVersion: version)
        }
        sliderWrites[id] = work
        // 合并连续拖动，避免把慢速 DDC 队列塞满过时的位置。
        queue.asyncAfter(deadline: .now() + 0.04, execute: work)
    }

    func refreshDisplays() {
        displayRefreshTimer?.invalidate()
        wakeRefreshTimer?.invalidate()
        generation += 1
        connection.invalidate()
        connection = BrightnessConnection()
        let generation = generation
        let connection = connection
        let displays = Displays.active()
        sliderWrites.values.forEach { $0.cancel() }
        sliderWrites = [:]
        displayStates = [:]
        loggedUnsupported = []
        displaysDidChange?()
        queue.async { [self] in
            guard connection.isValid else { return }
            recent = [:]
            hardware.prepare(displays: displays)
            for display in displays {
                let state = hardware.states[display.id]
                RuntimeLog.shared.write("display [\(display.name)] backend=\(state?.backend?.rawValue ?? "unavailable") \(state?.detail ?? "")")
            }
            publishStates(generation: generation)
        }
    }

    /// 菜单展开时异步读回实体按键等外部操作带来的变化。
    func refreshBrightness() {
        let generation = generation
        let connection = connection
        queue.async { [self] in
            guard connection.isValid else { return }
            hardware.refreshValues()
            recent = [:]
            publishStates(generation: generation)
        }
    }

    private func scheduleDisplayRefresh() {
        // 立即停用旧快照，等显示器完成握手再探测；睡醒较慢的屏幕再补一次。
        generation += 1
        connection.invalidate()
        displayStates = [:]
        displaysDidChange?()
        displayRefreshTimer?.invalidate()
        wakeRefreshTimer?.invalidate()
        sliderWrites.values.forEach { $0.cancel() }
        displayRefreshTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
            self?.refreshDisplays()
            self?.wakeRefreshTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
                self?.refreshDisplays()
            }
        }
    }

    /// 在后台队列复制快照，再回主线程发布；旧连接的回调不能覆盖新连接。
    private func publishStates(generation: Int, display: CGDirectDisplayID? = nil, writeVersion: Int? = nil) {
        let states = hardware.states
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == generation else { return }
            if let display {
                // 失败必须立即发布，即使队列后面还有更多旧按键。
                guard states[display]?.canChange == false || self.writeVersions[display] == writeVersion else { return }
                self.displayStates[display] = states[display]
            } else {
                self.displayStates = states
            }
            self.displaysDidChange?()
        }
    }

    private func nextWriteVersion(_ id: CGDirectDisplayID) -> Int {
        let version = (writeVersions[id] ?? 0) + 1
        writeVersions[id] = version
        return version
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

    func refreshPermission(promptIfNeeded: Bool = false) {
        permissionMonitor.refresh(isPaused: isPaused, promptIfNeeded: promptIfNeeded)
    }

    /// 在事件回调里（主线程）同步判断要不要接管；真正读写亮度丢到后台队列，避免卡住键盘事件。
    private func handleKey(_ key: MediaKeyEvent, flags: CGEventFlags) -> Bool {
        guard !isPaused else { return false }
        let option = flags.contains(.maskAlternate)
        let shift = flags.contains(.maskShift)
        // 单按 Option + 亮度键是系统的「打开显示器设置」，不接管。
        if option && !shift { return false }

        guard let target = targetDisplay(), !target.isBuiltin else { return false }
        guard displayStates[target.id]?.canChange == true else {
            if displayStates[target.id] != nil, loggedUnsupported.insert(target.id).inserted {
                RuntimeLog.shared.write("display \(target.id) [\(target.name)] brightness unavailable; passing key to system")
            }
            return false
        }

        let up = key.key == .brightnessUp
        let fine = option && shift
        let generation = generation
        let connection = connection
        let version = nextWriteVersion(target.id)
        queue.async {
            guard connection.isValid else { return }
            guard self.hardware.states[target.id]?.canChange == true else { return }
            guard let current = self.currentBrightness(target.id) else {
                self.publishStates(generation: generation, display: target.id, writeVersion: version)
                RuntimeLog.shared.write("read [\(target.name)] FAILED")
                return
            }
            guard connection.isValid else { return }
            let next = BrightnessStep.next(from: current, up: up, fine: fine)
            let ok = self.hardware.set(target.id, next)
            if ok { self.recent[target.id] = (next, Date()) }
            else { self.recent.removeValue(forKey: target.id) }
            self.publishStates(generation: generation, display: target.id, writeVersion: version)
            RuntimeLog.shared.write("\(up ? "up" : "down")\(fine ? " fine" : "") [\(target.name)] \(Self.percent(current)) -> \(Self.percent(next))\(ok ? "" : " FAILED")")
        }
        return true
    }

    /// 只在 queue 上调用。
    private func currentBrightness(_ id: CGDirectDisplayID) -> Float? {
        if let recent = recent[id], Date().timeIntervalSince(recent.at) < Self.recentWindow {
            return recent.value
        }
        return hardware.get(id)
    }

    static func percent(_ value: Float) -> String {
        "\(Int((value * 100).rounded()))%"
    }
}

/// 主线程在连接变化时失效；后台任务开始前检查，避免排队的旧按键写入新连接。
private final class BrightnessConnection {
    private let lock = NSLock()
    private var valid = true

    var isValid: Bool { lock.withLock { valid } }
    func invalidate() { lock.withLock { valid = false } }
}
