import XCTest
@testable import FocusBrightCore

final class DDCProtocolTests: XCTestCase {
    private func reply(current: UInt16 = 128, maximum: UInt16 = 255, opcode: UInt8 = 2, result: UInt8 = 0, command: UInt8 = 0x10) -> [UInt8] {
        var bytes: [UInt8] = [0x6e, 0x88, opcode, result, command, 0, UInt8(maximum >> 8), UInt8(maximum & 255), UInt8(current >> 8), UInt8(current & 255)]
        bytes.append(bytes.reduce(0x50, ^))
        return bytes
    }
    func testNonHundredMaximumAndSixteenBitValues() {
        let value = DDCProtocol.brightness(reply(current: 384, maximum: 512))
        XCTAssertEqual(value?.current, 384)
        XCTAssertEqual(value?.maximum, 512)
        XCTAssertEqual(DDCProtocol.request(value: 384), [0x51, 0x84, 0x03, 0x10, 0x01, 0x80, 0x29])
    }
    func testMalformedOrUnsupportedRepliesAreRejected() {
        XCTAssertNil(DDCProtocol.brightness(reply(opcode: 1)))
        XCTAssertNil(DDCProtocol.brightness(reply(result: 1)))
        XCTAssertNil(DDCProtocol.brightness(reply(command: 0x12)))
        XCTAssertNil(DDCProtocol.brightness(reply(current: 0, maximum: 0)))
        XCTAssertNil(DDCProtocol.brightness(reply(current: 101, maximum: 100)))
        var momentary = reply(); momentary[5] = 1; momentary[10] ^= 1
        XCTAssertNil(DDCProtocol.brightness(momentary))
        var corrupted = reply(); corrupted[9] ^= 1
        XCTAssertNil(DDCProtocol.brightness(corrupted))
        XCTAssertNil(DDCProtocol.brightness(Array(reply().dropLast())))
    }
    func testIdenticalDisplaysNeverReceiveArbitraryEndpoints() {
        XCTAssertEqual(DDCProtocol.uniqueMatches(scores: [[1, 1], [1, 1]]), [:])
        XCTAssertEqual(DDCProtocol.uniqueMatches(scores: [[1], [1]]), [:])
        XCTAssertEqual(DDCProtocol.uniqueMatches(scores: [[100, 1], [1, 100]]), [0: 0, 1: 1])
        XCTAssertEqual(DDCProtocol.uniqueMatches(scores: [[20, 1], [20, 0]]), [:])
        XCTAssertEqual(DDCProtocol.uniqueMatches(scores: [[0, 0]]), [:])
    }
    func testTransportSpecificGetChecksumsAndCommonSetChecksum() {
        // Fixed vectors from the upstream IntelDDC / Arm64DDC packet algorithms.
        XCTAssertEqual(DDCProtocol.request(), [0x51, 0x82, 0x01, 0x10, 0xac])
        XCTAssertEqual(DDCProtocol.ioAVRequest(), [0x82, 0x01, 0x10, 0xfd])
        XCTAssertEqual(DDCProtocol.ioAVRequest(value: 384), [0x84, 0x03, 0x10, 0x01, 0x80, 0x29])
        XCTAssertEqual(DDCProtocol.request(value: 0), [0x51, 0x84, 0x03, 0x10, 0, 0, 0xa8])
    }
    func testBrightnessWriteUsesReportedMaximumAndRejectsNonfinite() {
        XCTAssertEqual(DDCProtocol.rawBrightness(0.75, maximum: 512), 384)
        XCTAssertEqual(DDCProtocol.rawBrightness(0.5, maximum: 255), 128)
        XCTAssertEqual(DDCProtocol.rawBrightness(1, maximum: .max), .max)
        XCTAssertEqual(DDCProtocol.rawBrightness(-1, maximum: 255), 0)
        XCTAssertEqual(DDCProtocol.rawBrightness(2, maximum: 255), 255)
        XCTAssertNil(DDCProtocol.rawBrightness(.nan, maximum: 255))
        XCTAssertNil(DDCProtocol.rawBrightness(.infinity, maximum: 255))
        XCTAssertNil(DDCProtocol.rawBrightness(-.infinity, maximum: 255))
        XCTAssertNil(DDCProtocol.rawBrightness(0.5, maximum: 0))
    }
    func testInvalidEnvelopeRejectedEvenWithRecomputedChecksum() {
        for (index, replacement) in [(0, UInt8(0x50)), (1, UInt8(0x89)), (5, UInt8(1))] {
            var packet = reply()
            packet[index] = replacement
            packet[10] = packet.prefix(10).reduce(0x50, ^)
            XCTAssertNil(DDCProtocol.brightness(packet))
        }
        XCTAssertNil(DDCProtocol.brightness([]))
        XCTAssertNil(DDCProtocol.brightness(reply() + [0]))
        XCTAssertEqual(DDCProtocol.brightness(reply(current: 0, maximum: 65535))?.current, 0)
        XCTAssertEqual(DDCProtocol.brightness(reply(current: 65535, maximum: 65535))?.maximum, 65535)
    }
    func testProxyRouteIsLocalExplicitAndUnambiguous() {
        XCTAssertEqual(DDCProtocol.proxyRoute(ancestorNames: ["DCPAVServiceProxy", "dispext0:dcpav-service-epic:0", "dcpext0"]), "dispext0")
        XCTAssertEqual(DDCProtocol.proxyRoute(ancestorNames: ["disp1:dcpav-service-epic:2"]), "disp1")
        XCTAssertNil(DDCProtocol.proxyRoute(ancestorNames: ["DCPAVServiceProxy", "dcpext0"]))
        XCTAssertNil(DDCProtocol.proxyRoute(ancestorNames: [":dcpav-service-epic:0"]))
        XCTAssertNil(DDCProtocol.proxyRoute(ancestorNames: ["dispext0:dcpav-service-epic:"]))
        XCTAssertNil(DDCProtocol.proxyRoute(ancestorNames: ["dispext0:dcpav-service-epic:0", "dispext1:dcpav-service-epic:0"]))
    }
    func testAmbiguityDoesNotConsumeAnotherDisplaysUniqueEndpoint() {
        XCTAssertEqual(DDCProtocol.uniqueMatches(scores: [[100, 1, 1], [1, 1, 1], [1, 1, 1]]), [0: 0])
        XCTAssertEqual(DDCProtocol.uniqueMatches(scores: [[1, 100], [1, 1]]), [0: 1])
        XCTAssertEqual(DDCProtocol.uniqueMatches(scores: []), [:])
        XCTAssertEqual(DDCProtocol.uniqueMatches(scores: [[], []]), [:])
        XCTAssertEqual(DDCProtocol.uniqueMatches(scores: [[100], []]), [:])
    }

}
