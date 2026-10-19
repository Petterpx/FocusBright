import Foundation
import FocusBrightCore

final class Settings {
    static let shared = Settings()

    private let defaults = UserDefaults.standard
    private let pausedKey = "paused"
    private let followModeKey = "followMode"

    var paused: Bool {
        get { defaults.bool(forKey: pausedKey) }
        set { defaults.set(newValue, forKey: pausedKey) }
    }

    /// 没设置过时跟随焦点窗口。
    var followMode: FollowMode {
        get { defaults.string(forKey: followModeKey).flatMap(FollowMode.init(rawValue:)) ?? .focusedWindow }
        set { defaults.set(newValue.rawValue, forKey: followModeKey) }
    }
}
