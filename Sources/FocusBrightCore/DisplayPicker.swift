import CoreGraphics

/// 一块屏幕在全局坐标里的位置，左上角为原点（与 CGDisplayBounds、CGWindowList 一致）。
public struct DisplayFrame: Equatable {
    public let id: CGDirectDisplayID
    public let frame: CGRect

    public init(id: CGDirectDisplayID, frame: CGRect) {
        self.id = id
        self.frame = frame
    }
}

public enum FollowMode: String, CaseIterable {
    /// 前台应用最上层窗口所在的屏幕
    case focusedWindow
    /// 鼠标所在的屏幕
    case mouse
}

public enum DisplayPicker {
    /// 窗口跨屏时取重叠面积最大的那块。
    public static func display(for window: CGRect, in displays: [DisplayFrame]) -> CGDirectDisplayID? {
        var best: (id: CGDirectDisplayID, area: CGFloat)?
        for display in displays {
            let overlap = display.frame.intersection(window)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > 0, area > (best?.area ?? 0) {
                best = (display.id, area)
            }
        }
        return best?.id
    }

    public static func display(containing point: CGPoint, in displays: [DisplayFrame]) -> CGDirectDisplayID? {
        displays.first { $0.frame.contains(point) }?.id
    }

    /// 按跟随模式选屏；焦点窗口找不到时退回鼠标，都不行时用列表里第一块（主屏）。
    public static func pick(mode: FollowMode, focusedWindow: CGRect?, mouse: CGPoint, displays: [DisplayFrame]) -> CGDirectDisplayID? {
        if mode == .focusedWindow, let focusedWindow, let id = display(for: focusedWindow, in: displays) {
            return id
        }
        return display(containing: mouse, in: displays) ?? displays.first?.id
    }
}
