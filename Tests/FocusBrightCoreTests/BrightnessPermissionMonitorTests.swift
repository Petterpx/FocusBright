import XCTest
@testable import FocusBrightCore

final class BrightnessPermissionMonitorTests: XCTestCase {
    private final class Access {
        var trusted = false
        var listening = false
        var canStart = true
        var starts = 0
        var stops = 0
        var prompts: [Bool] = []

        lazy var monitor = BrightnessPermissionMonitor(
            isTrusted: { [unowned self] in self.prompts.append($0); return self.trusted },
            isListening: { [unowned self] in self.listening },
            startListening: { [unowned self] in
                self.starts += 1
                self.listening = self.canStart
                return self.canStart
            },
            stopListening: { [unowned self] in self.stops += 1; self.listening = false }
        )
    }

    func testGrantRevocationAndRegrantWithoutRestart() {
        let access = Access()
        var changes: [BrightnessPermissionStatus] = []
        access.monitor.statusDidChange = { changes.append($0) }
        access.monitor.refresh(isPaused: false)
        XCTAssertEqual(access.starts, 0)
        access.trusted = true
        access.monitor.refresh(isPaused: false)
        XCTAssertTrue(access.listening)
        access.trusted = false
        access.monitor.refresh(isPaused: false)
        XCTAssertFalse(access.listening)
        XCTAssertEqual(access.stops, 1)
        access.trusted = true
        access.monitor.refresh(isPaused: false)
        XCTAssertEqual(access.starts, 2)
        XCTAssertEqual(changes, [.running, .needsPermission, .running])
    }

    func testRepeatedBackgroundChecksDoNotPromptOrRestartListener() {
        let access = Access()
        access.trusted = true
        var changes = 0
        access.monitor.statusDidChange = { _ in changes += 1 }
        for _ in 0..<5 { access.monitor.refresh(isPaused: false) }
        XCTAssertEqual(access.starts, 1)
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(access.prompts, Array(repeating: false, count: 5))
        access.monitor.refresh(isPaused: false, promptIfNeeded: true)
        XCTAssertEqual(access.prompts.last, true)
    }

    func testListenerFailureDoesNotMisreportMissingPermissionAndRetries() {
        let access = Access()
        access.trusted = true
        access.canStart = false
        access.monitor.refresh(isPaused: false)
        XCTAssertEqual(access.monitor.status, .keyTapUnavailable)
        access.canStart = true
        access.monitor.refresh(isPaused: false)
        XCTAssertEqual(access.monitor.status, .running)
        XCTAssertEqual(access.starts, 2)
    }

    func testPausedPreferenceSurvivesPermissionRecovery() {
        let access = Access()
        access.monitor.refresh(isPaused: true)
        access.trusted = true
        access.monitor.refresh(isPaused: true)
        XCTAssertEqual(access.monitor.status, .paused)
        access.monitor.refresh(isPaused: false)
        XCTAssertEqual(access.monitor.status, .running)
        XCTAssertEqual(access.starts, 1)
    }
}
