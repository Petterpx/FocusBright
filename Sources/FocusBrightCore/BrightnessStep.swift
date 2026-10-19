import Foundation

/// 亮度步进，与系统亮度键一致：普通 1/16 一格，Option+Shift 细调 1/64 一格。
/// 当前值不在格点上时，先走到相邻格点，所以连按几次后总会落回整格。
public enum BrightnessStep {
    public static let normal: Float = 1.0 / 16
    public static let fine: Float = 1.0 / 64

    /// 读回来的亮度带 Float 误差（0.7499999），离格点这么近就当作在格点上。
    private static let tolerance: Float = 1e-3

    public static func next(from current: Float, up: Bool, fine isFine: Bool) -> Float {
        let step = isFine ? fine : normal
        let position = current / step
        let target = up ? (position + tolerance).rounded(.down) + 1 : (position - tolerance).rounded(.up) - 1
        return min(1, max(0, target * step))
    }
}
