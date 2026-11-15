import CoreGraphics
import Foundation

/// 两种硬件通道统一到 0...1。所有实例方法只在亮度后台队列调用。
final class DisplayBrightness {
    enum Backend: String {
        case apple = "DisplayServices"
        case ddc = "DDC/CI"
    }

    struct State {
        var backend: Backend?
        var value: Float?
        var detail: String

        var canChange: Bool { backend != nil && value != nil }
    }

    private var ddc = DDCBrightness()
    private(set) var states: [CGDirectDisplayID: State] = [:]

    static var nativeAvailable: Bool { AppleBrightness.isAvailable }

    /// 插拔、唤醒后丢弃旧的服务和量程，重新读取，防止误用上一次连接的端点。
    func prepare(displays: [DisplayInfo]) {
        states = [:]
        ddc = DDCBrightness()
        let native = displays.filter { AppleBrightness.canChange($0.id) }
        for display in native {
            if let value = AppleBrightness.get(display.id) {
                states[display.id] = State(backend: .apple, value: value, detail: "Apple 硬件亮度")
            }
        }

        let needsDDC = displays.filter { !$0.isBuiltin && states[$0.id] == nil }
        if !needsDDC.isEmpty { ddc.prepare(displays: displays) }
        for display in displays where states[display.id] == nil {
            if !display.isBuiltin, let value = ddc.get(display.id) {
                states[display.id] = State(backend: .ddc, value: value, detail: "DDC/CI 硬件亮度")
            } else {
                states[display.id] = State(
                    backend: nil,
                    value: nil,
                    detail: display.isBuiltin ? "Apple 亮度接口不可用" : ddc.diagnostic(display.id)
                )
            }
        }
    }

    func get(_ id: CGDirectDisplayID) -> Float? {
        let value: Float?
        switch states[id]?.backend {
        case .apple: value = AppleBrightness.get(id)
        case .ddc: value = ddc.get(id)
        case nil: return nil
        }
        if let value {
            states[id]?.value = value
        } else {
            states[id] = State(backend: nil, value: nil, detail: "读取亮度失败，请检查连接及 DDC/CI 开关后重新检测")
        }
        return value
    }

    @discardableResult
    func set(_ id: CGDirectDisplayID, _ value: Float) -> Bool {
        guard value.isFinite else { return false }
        let value = min(1, max(0, value))
        let ok: Bool
        switch states[id]?.backend {
        case .apple: ok = AppleBrightness.set(id, value)
        case .ddc: ok = ddc.set(id, value)
        case nil: return false
        }
        if ok {
            states[id]?.value = value
        } else {
            // 写失败后停止接管这块屏；下次重新检测成功才恢复。
            states[id] = State(backend: nil, value: nil, detail: "写入亮度失败，请检查连接及 DDC/CI 开关后重新检测")
        }
        return ok
    }

    func refreshValues() {
        for id in Array(states.keys) where states[id]?.canChange == true {
            if let value = get(id) { states[id]?.value = value }
        }
    }
}

/// Apple 自带屏和 Apple 外接显示器的原有通道。
private enum AppleBrightness {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanChangeFn = @convention(c) (CGDirectDisplayID) -> Bool

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getFn: GetFn? = symbol("DisplayServicesGetBrightness")
    private static let setFn: SetFn? = symbol("DisplayServicesSetBrightness")
    private static let canChangeFn: CanChangeFn? = symbol("DisplayServicesCanChangeBrightness")

    private static func symbol<T>(_ name: String) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    static var isAvailable: Bool { getFn != nil && setFn != nil }

    static func canChange(_ id: CGDirectDisplayID) -> Bool {
        guard isAvailable else { return false }
        // 老系统可能没有这个符号：能读出亮度就当作可调。
        return canChangeFn?(id) ?? (get(id) != nil)
    }

    static func get(_ id: CGDirectDisplayID) -> Float? {
        guard let getFn else { return nil }
        var value: Float = 0
        guard getFn(id, &value) == 0, value.isFinite, (0...1).contains(value) else { return nil }
        return value
    }

    @discardableResult
    static func set(_ id: CGDirectDisplayID, _ value: Float) -> Bool {
        guard let setFn else { return false }
        return setFn(id, min(1, max(0, value))) == 0
    }
}
