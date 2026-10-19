import AppKit
import CoreGraphics
import FocusBrightCore

/// 监听键盘亮度键（NX_SYSDEFINED 事件）。handler 返回 true 表示已处理，事件被吞掉，系统不会再调自带屏。
/// 拦截事件需要「辅助功能」权限，没有权限时 start() 返回 false。
final class BrightnessKeyTap {
    var handler: ((MediaKeyEvent, CGEventFlags) -> Bool)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// 按下时被吞掉的键，抬起也一并吞掉，避免系统只收到半个按键。
    private var swallowedKeys: Set<MediaKeyEvent.Key> = []

    /// NX_SYSDEFINED，CGEventType 里没有对应的 case。
    private static let systemDefinedType: UInt32 = 14

    var isRunning: Bool { tap != nil }

    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1) << Self.systemDefinedType
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let me = Unmanaged<BrightnessKeyTap>.fromOpaque(userInfo).takeUnretainedValue()
                return me.handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        swallowedKeys.removeAll()
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // 回调太慢或系统临时关掉了监听，重新打开。
            RuntimeLog.shared.write("event tap disabled (\(type.rawValue)), re-enabling")
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == Self.systemDefinedType,
              let nsEvent = NSEvent(cgEvent: event),
              let key = MediaKeyEvent(subtype: Int(nsEvent.subtype.rawValue), data1: nsEvent.data1)
        else { return Unmanaged.passUnretained(event) }

        if !key.isDown {
            return swallowedKeys.remove(key.key) != nil ? nil : Unmanaged.passUnretained(event)
        }
        if handler?(key, event.flags) == true {
            swallowedKeys.insert(key.key)
            return nil
        }
        swallowedKeys.remove(key.key)
        return Unmanaged.passUnretained(event)
    }
}
