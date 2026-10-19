import CoreGraphics
import XCTest
@testable import FocusBrightCore

final class DisplayPickerTests: XCTestCase {
    // 全局坐标，左上角为原点（与 CGWindowList / CGDisplayBounds 一致）。
    // MacBook 1512x982 在左，Studio Display 2560x1440 在右、顶边对齐。
    let builtin = DisplayFrame(id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))
    let studio = DisplayFrame(id: 2, frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440))
    var displays: [DisplayFrame] { [builtin, studio] }

    func testWindowGoesToDisplayWithLargestOverlap() {
        let window = CGRect(x: 1400, y: 100, width: 800, height: 600) // 112 宽在 MacBook，688 宽在 Studio
        XCTAssertEqual(DisplayPicker.display(for: window, in: displays), 2)
    }

    func testWindowFullyOnBuiltin() {
        let window = CGRect(x: 100, y: 100, width: 600, height: 400)
        XCTAssertEqual(DisplayPicker.display(for: window, in: displays), 1)
    }

    func testWindowOffAllDisplaysHasNoDisplay() {
        let window = CGRect(x: -5000, y: -5000, width: 100, height: 100)
        XCTAssertNil(DisplayPicker.display(for: window, in: displays))
    }

    func testPointPicksContainingDisplay() {
        XCTAssertEqual(DisplayPicker.display(containing: CGPoint(x: 2000, y: 1200), in: displays), 2)
        XCTAssertEqual(DisplayPicker.display(containing: CGPoint(x: 10, y: 10), in: displays), 1)
        XCTAssertNil(DisplayPicker.display(containing: CGPoint(x: 10, y: 1200), in: displays), "MacBook 下方的空白区域")
    }

    func testFocusModePrefersWindowThenFallsBackToMouse() {
        let window = CGRect(x: 1600, y: 100, width: 800, height: 600)
        let mouse = CGPoint(x: 10, y: 10)
        XCTAssertEqual(DisplayPicker.pick(mode: .focusedWindow, focusedWindow: window, mouse: mouse, displays: displays), 2)
        XCTAssertEqual(DisplayPicker.pick(mode: .focusedWindow, focusedWindow: nil, mouse: mouse, displays: displays), 1,
                       "前台应用没有窗口（比如只剩桌面）时退回鼠标所在屏幕")
    }

    func testMouseModeIgnoresWindow() {
        let window = CGRect(x: 1600, y: 100, width: 800, height: 600)
        XCTAssertEqual(DisplayPicker.pick(mode: .mouse, focusedWindow: window, mouse: CGPoint(x: 10, y: 10), displays: displays), 1)
    }

    func testNothingMatchesFallsBackToFirstDisplay() {
        XCTAssertEqual(DisplayPicker.pick(mode: .mouse, focusedWindow: nil, mouse: CGPoint(x: -1, y: -1), displays: displays), 1)
        XCTAssertNil(DisplayPicker.pick(mode: .mouse, focusedWindow: nil, mouse: .zero, displays: []))
    }
}
