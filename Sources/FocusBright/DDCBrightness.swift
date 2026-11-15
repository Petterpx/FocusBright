// Copyright © MonitorControl. @JoniVR, @theOneyouseek, @waydabber and others
// Intel transport adapted from IntelDDC.swift, @reitermarkus. See THIRD_PARTY_NOTICES.md.
import CoreGraphics
import Foundation
import IOKit
import IOKit.i2c
import FocusBrightCore

/// Called exclusively on the controller's serial brightness queue.
final class DDCBrightness {
    private struct Endpoint {
        let object: CFTypeRef?
        let framebuffer: io_service_t
        let info: NSDictionary
        let path: String
    }
    private typealias CreateAV = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias TransferAV = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> Int32
    private typealias DisplayInfoFn = @convention(c) (UInt32) -> Unmanaged<CFDictionary>?
    private let ioKit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
    private let coreDisplay = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY)
    private var endpoints: [Endpoint] = []
    private var matched: [CGDirectDisplayID: Int] = [:]
    private var maximums: [CGDirectDisplayID: UInt16] = [:]
    private var status: [CGDirectDisplayID: String] = [:]

    deinit {
        endpoints.filter { $0.framebuffer != 0 }.forEach { IOObjectRelease($0.framebuffer) }
        endpoints = [] // Release IOAV CF objects before unloading their framework.
        if let ioKit { dlclose(ioKit) }
        if let coreDisplay { dlclose(coreDisplay) }
    }
    private func symbol<T>(_ handle: UnsafeMutableRawPointer?, _ name: String, _: T.Type) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }
    private func property(_ entry: io_registry_entry_t, _ name: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
    private func path(_ entry: io_registry_entry_t) -> String {
        var bytes = [CChar](repeating: 0, count: 4096)
        guard IORegistryEntryGetPath(entry, kIOServicePlane, &bytes) == KERN_SUCCESS else { return "" }
        return String(cString: bytes)
    }
    private func entries(_ root: io_registry_entry_t, matching names: [String]) -> [io_service_t] {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var found: [io_service_t] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            var name = [CChar](repeating: 0, count: 128)
            IORegistryEntryGetName(entry, &name)
            if names.contains(String(cString: name)) || names.contains(where: { IOObjectConformsTo(entry, $0) != 0 }) { found.append(entry) }
            else { IOObjectRelease(entry) }
        }
        return found
    }
    func prepare(displays: [DisplayInfo]) {
        endpoints.filter { $0.framebuffer != 0 }.forEach { IOObjectRelease($0.framebuffer) }
        endpoints = []; matched = [:]; maximums = [:]; status = [:]
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        #if arch(arm64)
        if let create = symbol(ioKit, "IOAVServiceCreateWithService", CreateAV.self) {
            for proxy in entries(root, matching: ["DCPAVServiceProxy"]) {
                defer { IOObjectRelease(proxy) }
                guard property(proxy, "Location") as? String == "External" else { continue }
                // DCP proxies and their framebuffer are siblings under separate
                // controller branches. The epic service names the physical route
                // (for example "dispext0:dcpav-service-epic:0"). Resolve that route
                // explicitly instead of relying on global registry traversal order.
                var ancestor = proxy
                IOObjectRetain(ancestor)
                var ancestorNames: [String] = []
                for _ in 0..<32 {
                    var name = [CChar](repeating: 0, count: 128)
                    IORegistryEntryGetName(ancestor, &name)
                    let component = String(cString: name)
                    ancestorNames.append(component)
                    var parent: io_registry_entry_t = 0
                    guard IORegistryEntryGetParentEntry(ancestor, kIOServicePlane, &parent) == KERN_SUCCESS else { break }
                    IOObjectRelease(ancestor); ancestor = parent
                }
                IOObjectRelease(ancestor)
                guard let route = DDCProtocol.proxyRoute(ancestorNames: ancestorNames) else { continue }
                let frames = entries(root, matching: ["AppleCLCD2", "IOMobileFramebufferShim"])
                defer { frames.forEach { IOObjectRelease($0) } }
                let candidates = frames.filter { frame in
                    var parent: io_registry_entry_t = 0
                    guard IORegistryEntryGetParentEntry(frame, kIOServicePlane, &parent) == KERN_SUCCESS else { return false }
                    defer { IOObjectRelease(parent) }
                    var name = [CChar](repeating: 0, count: 128)
                    IORegistryEntryGetName(parent, &name)
                    return String(cString: name) == route
                }
                guard candidates.count == 1, let frame = candidates.first,
                      let attrs = property(frame, "DisplayAttributes") as? NSDictionary,
                      let service = create(kCFAllocatorDefault, proxy)?.takeRetainedValue() else { continue }
                let info = NSMutableDictionary(dictionary: attrs)
                info["EDID UUID"] = property(frame, "EDID UUID")
                endpoints.append(Endpoint(object: service, framebuffer: 0, info: info, path: path(frame)))
            }
        }
        #else
        for frame in entries(root, matching: ["IOFramebuffer", "AppleIntelFramebuffer", "AMDFramebuffer"]) {
            var count: IOItemCount = 0
            if IOFBGetI2CInterfaceCount(frame, &count) == KERN_SUCCESS, count > 0 {
                let info = IODisplayCreateInfoDictionary(frame, IOOptionBits(kIODisplayOnlyPreferredName)).takeRetainedValue() as NSDictionary
                endpoints.append(Endpoint(object: nil, framebuffer: frame, info: info, path: info[kIODisplayLocationKey] as? String ?? ""))
            } else { IOObjectRelease(frame) }
        }
        #endif
        let external = displays.filter { !$0.isBuiltin }
        let infoFn = symbol(coreDisplay, "CoreDisplay_DisplayCreateInfoDictionary", DisplayInfoFn.self)
        let scores = external.map { display -> [Int] in
            let info = infoFn?(display.id)?.takeRetainedValue() as NSDictionary? ?? [:]
            return endpoints.map { endpoint in
                if let location = info[kIODisplayLocationKey] as? String, !location.isEmpty, location == endpoint.path { return 100 }
                #if arch(arm64)
                let uuid = (endpoint.info["EDID UUID"] as? String ?? "").uppercased()
                let vendorProduct = String(format: "%04X%02X%02X", CGDisplayVendorNumber(display.id), CGDisplayModelNumber(display.id) & 255, (CGDisplayModelNumber(display.id) >> 8) & 255)
                guard uuid.hasPrefix(vendorProduct) else { return 0 }
                let product = endpoint.info["ProductAttributes"] as? NSDictionary
                let serial = (product?["SerialNumber"] as? NSNumber)?.uint32Value ?? 0
                #else
                guard (endpoint.info[kDisplayVendorID] as? NSNumber)?.uint32Value == CGDisplayVendorNumber(display.id),
                      (endpoint.info[kDisplayProductID] as? NSNumber)?.uint32Value == CGDisplayModelNumber(display.id) else { return 0 }
                let serial = (endpoint.info[kDisplaySerialNumber] as? NSNumber)?.uint32Value ?? 0
                #endif
                let displaySerial = CGDisplaySerialNumber(display.id)
                if displaySerial != 0, serial != 0 { return displaySerial == serial ? 20 : 0 }
                return 1
            }
        }
        for (row, column) in DDCProtocol.uniqueMatches(scores: scores) { matched[external[row].id] = column }
        for display in external { status[display.id] = matched[display.id] == nil ? "DDC endpoint unavailable or ambiguous" : "DDC endpoint matched; awaiting probe" }
    }
    func get(_ id: CGDirectDisplayID) -> Float? {
        guard let index = matched[id] else { return nil }
        for _ in 0..<2 {
            if let reply = transfer(endpoints[index], value: nil), let brightness = DDCProtocol.brightness(reply) {
                maximums[id] = brightness.maximum
                status[id] = "DDC VCP 0x10 supported (maximum \(brightness.maximum))"
                return Float(brightness.current) / Float(brightness.maximum)
            }
            usleep(20_000)
        }
        maximums[id] = nil
        status[id] = "DDC read failed or unsupported VCP 0x10 reply"
        return nil
    }
    @discardableResult func set(_ id: CGDirectDisplayID, _ value: Float) -> Bool {
        guard let index = matched[id], let maximum = maximums[id],
              let raw = DDCProtocol.rawBrightness(value, maximum: maximum) else { return false }
        for _ in 0..<2 {
            if transfer(endpoints[index], value: raw) != nil { return true }
            usleep(20_000)
        }
        status[id] = "DDC write failed"
        return false
    }
    func diagnostic(_ id: CGDirectDisplayID) -> String { status[id] ?? "No DDC endpoint" }
    private func transfer(_ endpoint: Endpoint, value: UInt16?) -> [UInt8]? {
        var packet = DDCProtocol.request(value: value)
        var reply = [UInt8](repeating: 0, count: 11)
        #if arch(arm64)
        guard let object = endpoint.object,
              let write = symbol(ioKit, "IOAVServiceWriteI2C", TransferAV.self),
              let read = symbol(ioKit, "IOAVServiceReadI2C", TransferAV.self) else { return nil }
        packet = DDCProtocol.ioAVRequest(value: value)
        usleep(10_000)
        guard packet.withUnsafeMutableBytes({ write(object, 0x37, 0x51, $0.baseAddress!, UInt32($0.count)) }) == 0 else { return nil }
        if value != nil { return [] }
        usleep(50_000)
        guard reply.withUnsafeMutableBytes({ read(object, 0x37, 0, $0.baseAddress!, UInt32($0.count)) }) == 0 else { return nil }
        return reply
        #else
        var count: IOItemCount = 0
        guard IOFBGetI2CInterfaceCount(endpoint.framebuffer, &count) == KERN_SUCCESS else { return nil }
        for bus in 0..<count {
            var interface: io_service_t = 0
            guard IOFBCopyI2CInterfaceForBus(endpoint.framebuffer, bus, &interface) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(interface) }
            var connection: IOI2CConnectRef?
            guard IOI2CInterfaceOpen(interface, 0, &connection) == KERN_SUCCESS else { continue }
            defer { IOI2CInterfaceClose(connection, 0) }
            let types = (property(interface, kIOI2CTransactionTypesKey) as? NSNumber)?.uint64Value ?? 0
            let replyType = (types & (1 << kIOI2CDDCciReplyTransactionType)) != 0 ? kIOI2CDDCciReplyTransactionType : kIOI2CSimpleTransactionType
            var request = IOI2CRequest()
            request.sendAddress = 0x6e
            request.sendTransactionType = IOOptionBits(kIOI2CSimpleTransactionType)
            request.sendBytes = UInt32(packet.count)
            request.replyAddress = 0x6f
            request.replySubAddress = 0x51
            request.replyTransactionType = value == nil ? IOOptionBits(replyType) : IOOptionBits(kIOI2CNoTransactionType)
            request.replyBytes = value == nil ? UInt32(reply.count) : 0
            request.minReplyDelay = 50_000_000
            let succeeded = packet.withUnsafeMutableBytes { send in
                reply.withUnsafeMutableBytes { receive in
                    request.sendBuffer = vm_address_t(bitPattern: send.baseAddress!)
                    request.replyBuffer = vm_address_t(bitPattern: receive.baseAddress!)
                    return IOI2CSendRequest(connection, 0, &request) == KERN_SUCCESS && request.result == KERN_SUCCESS
                }
            }
            if succeeded { return value == nil ? reply : [] }
        }
        return nil
        #endif
    }
}
