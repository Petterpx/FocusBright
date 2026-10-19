import XCTest
@testable import FocusBrightCore

final class BrightnessStepTests: XCTestCase {
    func testStepsOnSixteenthGrid() {
        XCTAssertEqual(BrightnessStep.next(from: 0.75, up: true, fine: false), 13.0 / 16, accuracy: 1e-6)
        XCTAssertEqual(BrightnessStep.next(from: 0.75, up: false, fine: false), 11.0 / 16, accuracy: 1e-6)
    }

    /// 实机 Studio Display 读出来是 0.694177，不在格点上：先对齐到相邻格点，而不是在原值上加减。
    func testOffGridValueSnapsToNeighbouringGridPoint() {
        XCTAssertEqual(BrightnessStep.next(from: 0.694177, up: true, fine: false), 12.0 / 16, accuracy: 1e-6)
        XCTAssertEqual(BrightnessStep.next(from: 0.694177, up: false, fine: false), 11.0 / 16, accuracy: 1e-6)
    }

    /// Float 读回来常带误差（0.7499999），不能因此被当成格点下方而多走或少走一格。
    func testFloatNoiseAroundGridPointCountsAsOnGrid() {
        XCTAssertEqual(BrightnessStep.next(from: 0.7499999, up: true, fine: false), 13.0 / 16, accuracy: 1e-6)
        XCTAssertEqual(BrightnessStep.next(from: 0.7500001, up: false, fine: false), 11.0 / 16, accuracy: 1e-6)
    }

    func testFineStepUsesSixtyFourthGrid() {
        XCTAssertEqual(BrightnessStep.next(from: 0.5, up: true, fine: true), 33.0 / 64, accuracy: 1e-6)
        XCTAssertEqual(BrightnessStep.next(from: 0.5, up: false, fine: true), 31.0 / 64, accuracy: 1e-6)
    }

    func testClampsAtBothEnds() {
        XCTAssertEqual(BrightnessStep.next(from: 1, up: true, fine: false), 1)
        XCTAssertEqual(BrightnessStep.next(from: 0.98, up: true, fine: false), 1)
        XCTAssertEqual(BrightnessStep.next(from: 0, up: false, fine: false), 0)
        XCTAssertEqual(BrightnessStep.next(from: 0.02, up: false, fine: false), 0)
    }
}
