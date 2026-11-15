/// 权限和事件监听分别检查，避免把监听创建失败误报为未授权。
public enum BrightnessPermissionStatus: Equatable {
    case needsPermission
    case keyTapUnavailable
    case running
    case paused
}

/// 由主线程驱动；主动请求可以弹系统提示，被动轮询永远不弹提示。
public final class BrightnessPermissionMonitor {
    public var statusDidChange: ((BrightnessPermissionStatus) -> Void)?
    public private(set) var status: BrightnessPermissionStatus = .needsPermission

    private let isTrusted: (Bool) -> Bool
    private let isListening: () -> Bool
    private let startListening: () -> Bool
    private let stopListening: () -> Void

    public init(
        isTrusted: @escaping (Bool) -> Bool,
        isListening: @escaping () -> Bool,
        startListening: @escaping () -> Bool,
        stopListening: @escaping () -> Void
    ) {
        self.isTrusted = isTrusted
        self.isListening = isListening
        self.startListening = startListening
        self.stopListening = stopListening
    }

    public func refresh(isPaused: Bool, promptIfNeeded: Bool = false) {
        guard isTrusted(promptIfNeeded) else {
            if isListening() { stopListening() }
            update(.needsPermission)
            return
        }
        guard isListening() || startListening() else {
            update(.keyTapUnavailable)
            return
        }
        update(isPaused ? .paused : .running)
    }

    private func update(_ newStatus: BrightnessPermissionStatus) {
        guard status != newStatus else { return }
        status = newStatus
        statusDidChange?(newStatus)
    }
}
