/// NX_SYSDEFINED 事件里的亮度键。其它媒体键（音量、播放等）一律不认。
public struct MediaKeyEvent: Equatable {
    public enum Key: Equatable {
        case brightnessUp
        case brightnessDown
    }

    public let key: Key
    public let isDown: Bool
    public let isRepeat: Bool

    public init(key: Key, isDown: Bool, isRepeat: Bool) {
        self.key = key
        self.isDown = isDown
        self.isRepeat = isRepeat
    }

    /// NX_SUBTYPE_AUX_CONTROL_BUTTONS
    static let auxControlSubtype = 8
    /// NX_KEYTYPE_BRIGHTNESS_UP / NX_KEYTYPE_BRIGHTNESS_DOWN
    static let brightnessUpCode = 2
    static let brightnessDownCode = 3

    /// data1 布局：高 16 位是键码；低 16 位里高字节 0x0A 表示按下、0x0B 抬起，最低位表示自动重复。
    public init?(subtype: Int, data1: Int) {
        guard subtype == Self.auxControlSubtype else { return nil }
        let code = (data1 & 0xFFFF_0000) >> 16
        let flags = data1 & 0xFFFF
        switch code {
        case Self.brightnessUpCode: key = .brightnessUp
        case Self.brightnessDownCode: key = .brightnessDown
        default: return nil
        }
        isDown = (flags & 0xFF00) >> 8 == 0x0A
        isRepeat = flags & 0x1 == 1
    }
}
