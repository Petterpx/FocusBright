import AppKit
import CoreGraphics
import FocusBrightCore

struct DisplayInfo {
    let id: CGDirectDisplayID
    let name: String
    let isBuiltin: Bool
    let frame: CGRect

    var displayFrame: DisplayFrame { DisplayFrame(id: id, frame: frame) }
}

enum Displays {
    /// 当前在用的屏幕，主屏排第一。只在主线程调用（要读 NSScreen 的名字）。
    static func active() -> [DisplayInfo] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }

        var names: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            if let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID {
                names[id] = screen.localizedName
            }
        }

        let main = CGMainDisplayID()
        return ids.prefix(Int(count))
            // 镜像屏共用一个画面，只保留被镜像的那块。
            .filter { CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }
            .sorted { lhs, _ in lhs == main }
            .map { id in
                let builtin = CGDisplayIsBuiltin(id) != 0
                return DisplayInfo(
                    id: id,
                    name: names[id] ?? (builtin ? "内建显示器" : "显示器 \(id)"),
                    isBuiltin: builtin,
                    frame: CGDisplayBounds(id)
                )
            }
    }
}
