import CoreGraphics
import Foundation

/// 通过私有框架 DisplayServices 读写亮度。系统控制中心的亮度滑条走的就是它，
/// 支持 MacBook 自带屏和 Apple 显示器（Studio Display、Pro Display XDR 等），不支持走 DDC 的第三方显示器。
enum DisplayBrightness {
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
        return getFn(id, &value) == 0 ? value : nil
    }

    @discardableResult
    static func set(_ id: CGDirectDisplayID, _ value: Float) -> Bool {
        guard let setFn else { return false }
        return setFn(id, min(1, max(0, value))) == 0
    }
}
