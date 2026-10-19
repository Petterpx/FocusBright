import AppKit
import CoreGraphics

enum FocusLocator {
    /// 前台应用最上层普通窗口的位置（全局坐标，左上角为原点）。
    /// 用 CGWindowList 只读窗口边框，不读标题，所以不需要屏幕录制权限。
    static func frontmostWindowFrame() -> CGRect? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }

        // 列表按前后顺序排，第一个属于前台应用的普通层窗口就是它最上面的窗口。
        for window in windows {
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
                  window[kCGWindowLayer as String] as? Int == 0,
                  let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width >= minimumSide, bounds.height >= minimumSide
            else { continue }
            return bounds
        }
        return nil
    }

    /// 鼠标位置，同样是左上角为原点的全局坐标（NSEvent.mouseLocation 是左下角原点，不能直接用）。
    static func mouseLocation() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    /// 有些应用会挂几像素的隐形窗口，跳过它们。
    private static let minimumSide: CGFloat = 40
}
