import AppKit

/// A reusable, passive status window. Only explicit actions activate the app.
final class PermissionSetupWindow: NSObject {
    let window: NSWindow
    private let controller: BrightnessController
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let statusIcon = NSImageView()
    private let repairButton = NSButton(title: "修复旧授权…", target: nil, action: nil)
    private let retryButton = NSButton(title: "重新检查", target: nil, action: nil)
    private let dragArrow = UpwardDragIndicator()
    private var status: BrightnessController.Status
    private var repairing = false
    private let isInstalledApp = Bundle.main.bundleURL.pathExtension == "app"
        && Bundle.main.bundleIdentifier == "dev.petterp.FocusBright"

    init(controller: BrightnessController) {
        self.controller = controller
        status = controller.status
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 530),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "FocusBright 权限设置"
        window.isReleasedWhenClosed = false
        window.center()
        buildContent()
        update(status: status)
    }

    func show() {
        update(status: controller.status)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func update(status: BrightnessController.Status) {
        self.status = status
        let symbol: String
        switch status {
        case .running:
            statusLabel.stringValue = "已授权 · 亮度键接管已就绪"
            symbol = "checkmark.circle.fill"
            statusIcon.contentTintColor = .systemGreen
        case .paused:
            statusLabel.stringValue = "已授权 · 当前已暂停接管亮度键"
            symbol = "pause.circle.fill"
            statusIcon.contentTintColor = .secondaryLabelColor
        case .needsPermission:
            statusLabel.stringValue = "等待辅助功能授权"
            symbol = "lock.circle.fill"
            statusIcon.contentTintColor = .systemOrange
        case .keyTapUnavailable:
            statusLabel.stringValue = "已授权 · 亮度键监听尚未启动，请重新检查"
            symbol = "exclamationmark.circle.fill"
            statusIcon.contentTintColor = .systemOrange
        }
        statusIcon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: statusLabel.stringValue)
        repairButton.isHidden = status != .needsPermission
        repairButton.isEnabled = isInstalledApp && !repairing
        retryButton.isEnabled = !repairing
        dragArrow.setAnimating(status == .needsPermission)
    }

    private func buildContent() {
        let content = NSView()
        window.contentView = content
        let icon = DraggableApplicationIcon(url: Bundle.main.bundleURL)
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([icon.widthAnchor.constraint(equalToConstant: 64), icon.heightAnchor.constraint(equalToConstant: 64)])
        let dragTarget = NSStackView(views: [dragArrow, icon])
        dragTarget.orientation = .vertical
        dragTarget.alignment = .centerX
        dragTarget.spacing = 4
        let title = label("让亮度键跟随你的屏幕", size: 25, weight: .semibold)
        let explanation = label("FocusBright 需要辅助功能权限来识别并接管亮度键，\n把亮度调节交给你正在使用的屏幕。", size: 13)
        explanation.textColor = .secondaryLabelColor
        let dragHint = label("按住上方应用图标，向上拖入系统权限列表", size: 12)
        dragHint.textColor = .secondaryLabelColor
        let header = NSStackView(views: [dragTarget, title, explanation, dragHint])
        header.orientation = .vertical
        header.alignment = .centerX
        header.spacing = 8

        statusIcon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([statusIcon.widthAnchor.constraint(equalToConstant: 20), statusIcon.heightAnchor.constraint(equalToConstant: 20)])
        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        let statusRow = NSStackView(views: [statusIcon, statusLabel])
        statusRow.spacing = 9
        let statusBox = NSBox()
        statusBox.boxType = .custom
        statusBox.borderWidth = 0
        statusBox.fillColor = .controlBackgroundColor
        statusBox.cornerRadius = 10
        statusBox.contentViewMargins = NSSize(width: 14, height: 12)
        statusBox.contentView = statusRow

        let steps = NSStackView(views: [
            step("1", "打开辅助功能设置", "点击下方按钮，进入系统的权限列表。"),
            step("2", "添加 FocusBright", "将上方图标拖入列表，或在 Finder 中找到应用后拖入。"),
            step("3", "打开右侧开关", "授权后自动生效；此窗口会实时显示状态。")
        ])
        steps.orientation = .vertical
        steps.alignment = .leading
        steps.spacing = 12
        let open = NSButton(title: "打开辅助功能设置", target: self, action: #selector(openSettings))
        open.bezelStyle = .rounded
        open.keyEquivalent = "\r"
        open.hasDestructiveAction = false
        let reveal = NSButton(title: "在 Finder 中显示", target: self, action: #selector(revealApplication))
        reveal.bezelStyle = .rounded
        reveal.isEnabled = isInstalledApp
        let actions = NSStackView(views: [open, reveal])
        actions.spacing = 10
        repairButton.target = self
        repairButton.action = #selector(repairAuthorization)
        repairButton.bezelStyle = .inline
        repairButton.toolTip = isInstalledApp ? "仅重置 FocusBright 的辅助功能授权" : "请运行打包后的 FocusBright.app 后修复授权"
        retryButton.target = self
        retryButton.action = #selector(recheck)
        retryButton.bezelStyle = .inline
        let footer = NSStackView(views: [retryButton, repairButton])
        footer.spacing = 18
        let stack = NSStackView(views: [header, statusBox, steps, actions, footer])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -32),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20),
            statusBox.widthAnchor.constraint(equalTo: stack.widthAnchor),
            steps.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    private func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.alignment = .center
        return field
    }

    private func step(_ number: String, _ title: String, _ detail: String) -> NSView {
        let badge = label(number, size: 13, weight: .semibold)
        badge.textColor = .secondaryLabelColor
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.widthAnchor.constraint(equalToConstant: 22).isActive = true
        let heading = label(title, size: 13, weight: .semibold)
        let body = label(detail, size: 12)
        heading.alignment = .left
        body.alignment = .left
        body.textColor = .secondaryLabelColor
        let text = NSStackView(views: [heading, body])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 4
        let row = NSStackView(views: [badge, text])
        row.alignment = .top
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        text.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            row.widthAnchor.constraint(equalToConstant: 456),
            text.widthAnchor.constraint(equalToConstant: 426),
            heading.widthAnchor.constraint(equalTo: text.widthAnchor),
            body.widthAnchor.constraint(equalTo: text.widthAnchor)
        ])
        return row
    }

    @objc private func recheck() { controller.refreshPermission() }

    @objc private func openSettings() {
        controller.refreshPermission(promptIfNeeded: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func revealApplication() {
        guard isInstalledApp else { return }
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    @objc private func repairAuthorization() {
        guard status == .needsPermission, isInstalledApp, !repairing,
              let bundleID = Bundle.main.bundleIdentifier, bundleID == "dev.petterp.FocusBright" else { return }
        let alert = NSAlert()
        alert.messageText = "重置 FocusBright 的旧授权？"
        alert.informativeText = "此操作仅重置 FocusBright 的辅助功能授权，不影响其他应用。完成后，需要将当前应用重新添加到辅助功能列表并打开开关。"
        alert.addButton(withTitle: "重置并重新授权")
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            self.resetAuthorization(bundleID: bundleID)
        }
    }

    private func resetAuthorization(bundleID: String) {
        repairing = true
        update(status: status)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            process.arguments = ["reset", "Accessibility", bundleID]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            let errorMessage: String?
            do {
                try process.run()
                process.waitUntilExit()
                errorMessage = process.terminationStatus == 0 ? nil : "系统未能重置授权（退出码 \(process.terminationStatus)）。请在辅助功能列表中手动移除 FocusBright 后重新添加。"
            } catch { errorMessage = error.localizedDescription }
            DispatchQueue.main.async {
                guard let self else { return }
                self.repairing = false
                self.controller.refreshPermission()
                self.update(status: self.controller.status)
                if let errorMessage {
                    let alert = NSAlert()
                    alert.messageText = "授权重置失败"
                    alert.informativeText = errorMessage
                    alert.beginSheetModal(for: self.window)
                } else {
                    self.revealApplication()
                    self.openSettings()
                }
            }
        }
    }
}

/// 用原生图层动画提示拖动方向；减少动态效果时保留静态箭头。
private final class UpwardDragIndicator: NSImageView {
    private var shouldAnimate = false
    private var motionObserver: NSObjectProtocol?

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 28),
            heightAnchor.constraint(equalToConstant: 30)
        ])
        image = NSImage(systemSymbolName: "arrow.up", accessibilityDescription: "向上拖动应用图标")
        contentTintColor = .systemOrange
        imageScaling = .scaleProportionallyUpOrDown
        wantsLayer = true
        setAccessibilityLabel("向上拖入系统权限列表")
        motionObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in self?.refreshAnimation() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        if let motionObserver { NSWorkspace.shared.notificationCenter.removeObserver(motionObserver) }
    }

    func setAnimating(_ enabled: Bool) {
        shouldAnimate = enabled
        refreshAnimation()
    }

    private func refreshAnimation() {
        guard let layer else { return }
        layer.removeAnimation(forKey: "dragUp")
        guard shouldAnimate, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let movement = CAKeyframeAnimation(keyPath: "transform.translation.y")
        movement.values = [-3, 5, 5]
        movement.keyTimes = [0, 0.7, 1]
        movement.duration = 1.8
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.25, 1, 0]
        fade.keyTimes = [0, 0.45, 1]
        fade.duration = 1.8
        let group = CAAnimationGroup()
        group.animations = [movement, fade]
        group.duration = 1.8
        group.repeatCount = .infinity
        group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(group, forKey: "dragUp")
    }
}

/// Exports the actual app URL, allowing System Settings to import the application.
private final class DraggableApplicationIcon: NSImageView, NSDraggingSource {
    private let applicationURL: URL
    init(url: URL) {
        applicationURL = url
        super.init(frame: .zero)
        image = NSWorkspace.shared.icon(forFile: url.path)
        imageScaling = .scaleProportionallyUpOrDown
        setAccessibilityLabel("FocusBright 应用图标")
        setAccessibilityHelp("可拖入系统设置的辅助功能列表；也可使用在 Finder 中显示按钮")
        toolTip = "拖入辅助功能列表以添加 FocusBright"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func mouseDown(with event: NSEvent) {
        guard applicationURL.pathExtension == "app", let image else { return }
        let item = NSDraggingItem(pasteboardWriter: applicationURL as NSURL)
        item.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
}
