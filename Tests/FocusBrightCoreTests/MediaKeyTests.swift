import XCTest
@testable import FocusBrightCore

final class MediaKeyTests: XCTestCase {
    /// data1 = keyCode << 16 | (0x0A 按下 / 0x0B 抬起) << 8 | repeat
    func data1(code: Int, down: Bool, repeat isRepeat: Bool = false) -> Int {
        (code << 16) | ((down ? 0x0A : 0x0B) << 8) | (isRepeat ? 1 : 0)
    }

    // 以下取值都来自 macOS 27 实机抓包：F2 是 2，F1 是 3。
    func testDecodesBrightnessUpDown() {
        XCTAssertEqual(MediaKeyEvent(subtype: 8, data1: data1(code: 2, down: true)),
                       MediaKeyEvent(key: .brightnessUp, isDown: true, isRepeat: false))
        XCTAssertEqual(MediaKeyEvent(subtype: 8, data1: data1(code: 3, down: false)),
                       MediaKeyEvent(key: .brightnessDown, isDown: false, isRepeat: false))
    }

    func testDecodesRepeat() {
        XCTAssertEqual(MediaKeyEvent(subtype: 8, data1: data1(code: 3, down: true, repeat: true))?.isRepeat, true)
    }

    func testIgnoresOtherMediaKeysAndSubtypes() {
        XCTAssertNil(MediaKeyEvent(subtype: 8, data1: data1(code: 0, down: true)), "音量加")
        XCTAssertNil(MediaKeyEvent(subtype: 8, data1: data1(code: 16, down: true)), "播放")
        XCTAssertNil(MediaKeyEvent(subtype: 7, data1: data1(code: 2, down: true)), "subtype 7 是鼠标按键")
    }
}
