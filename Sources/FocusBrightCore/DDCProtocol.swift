/// DDC/CI VCP brightness framing, independent of the transport.
public enum DDCProtocol {
    public static func request(value: UInt16? = nil) -> [UInt8] {
        var bytes: [UInt8] = value.map { [0x51, 0x84, 0x03, 0x10, UInt8($0 >> 8), UInt8($0 & 255)] }
            ?? [0x51, 0x82, 0x01, 0x10]
        bytes.append(bytes.reduce(0x6e, ^))
        return bytes
    }
    /// IOAV takes source subaddress 0x51 as a separate argument. Its get-VCP
    /// request checksum omits that source byte, unlike the Intel wire packet.
    /// Set-VCP retains the standard checksum (MonitorControl ARM convention).
    public static func ioAVRequest(value: UInt16? = nil) -> [UInt8] {
        var packet = Array(request(value: value).dropFirst())
        if value == nil { packet[packet.count - 1] ^= 0x51 }
        return packet
    }
    public static func rawBrightness(_ value: Float, maximum: UInt16) -> UInt16? {
        guard value.isFinite, maximum > 0 else { return nil }
        return UInt16((min(1, max(0, value)) * Float(maximum)).rounded())
    }
    /// Extract a physical route from the proxy's own ancestor names, never
    /// from another proxy encountered earlier during registry enumeration.
    public static func proxyRoute(ancestorNames: [String]) -> String? {
        let routes = Set(ancestorNames.compactMap { name -> String? in
            guard let marker = name.range(of: ":dcpav-service-epic:"),
                  marker.lowerBound != name.startIndex,
                  UInt(name[marker.upperBound...]) != nil else { return nil }
            return String(name[..<marker.lowerBound])
        })
        return routes.count == 1 ? routes.first : nil
    }
    public static func brightness(_ bytes: [UInt8]) -> (current: UInt16, maximum: UInt16)? {
        guard bytes.count == 11, bytes[0] == 0x6e, bytes[1] == 0x88,
              bytes[2] == 0x02, bytes[3] == 0, bytes[4] == 0x10, bytes[5] == 0,
              bytes.reduce(UInt8(0x50), ^) == 0 else { return nil }
        let maximum = UInt16(bytes[6]) << 8 | UInt16(bytes[7])
        let current = UInt16(bytes[8]) << 8 | UInt16(bytes[9])
        guard maximum > 0, current <= maximum else { return nil }
        return (current, maximum)
    }
    /// Only accept mutual, unique best matches; ties never depend on enumeration order.
    public static func uniqueMatches(scores: [[Int]]) -> [Int: Int] {
        guard let columns = scores.first?.count, scores.allSatisfy({ $0.count == columns }) else { return [:] }
        var result: [Int: Int] = [:]
        for (row, values) in scores.enumerated() {
            guard let best = values.max(), best > 0,
                  values.filter({ $0 == best }).count == 1,
                  let column = values.firstIndex(of: best) else { continue }
            let competitors = scores.map { $0[column] }
            guard competitors.max() == best, competitors.filter({ $0 == best }).count == 1 else { continue }
            result[row] = column
        }
        return result
    }
}
