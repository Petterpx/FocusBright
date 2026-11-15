import AppKit
import FocusBrightCore

final class StatusMenu: NSObject {
    private let controller: BrightnessController
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let permissionItem = NSMenuItem(title: "打开「辅助功能」设置…", action: #selector(openAccessibilitySettings), keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "暂停接管亮度键", action: #selector(togglePause), keyEquivalent: "")
    private let launchItem = NSMenuItem(title: "开机启动", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    private let followMenu = NSMenu()
    /// 每块屏一个滑条，菜单每次展开时重建（屏幕可能刚插拔过）。
    private var displayItems: [NSMenuItem] = []
    private let displaysAnchor = NSMenuItem.separator()
    private var menuIsOpen = false

    init(controller: BrightnessController) {
        self.controller = controller
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        statusItem.button?.toolTip = "FocusBright"
        buildMenu()
        statusItem.menu = menu
        apply(status: controller.status)
        controller.statusDidChange = { [weak self] status in
            DispatchQueue.main.async { self?.apply(status: status) }
        }
        controller.displaysDidChange = { [weak self] in
            guard let self, self.menuIsOpen else { return }
            self.updateDisplayItems()
        }
    }

    private func buildMenu() {
        menu.delegate = self
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        permissionItem.target = self
        menu.addItem(permissionItem)
        menu.addItem(displaysAnchor)
        // 屏幕滑条插在这里
        menu.addItem(.separator())
        let detectItem = NSMenuItem(title: "重新检测显示器", action: #selector(detectDisplays), keyEquivalent: "")
        detectItem.target = self
        menu.addItem(detectItem)

        for mode in FollowMode.allCases {
            let item = NSMenuItem(title: Self.title(for: mode), action: #selector(selectFollowMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            followMenu.addItem(item)
        }
        refreshFollowMenu()
        let followParent = NSMenuItem(title: "亮度键调节", action: nil, keyEquivalent: "")
        followParent.submenu = followMenu
        menu.addItem(followParent)

        pauseItem.target = self
        pauseItem.state = controller.isPaused ? .on : .off
        menu.addItem(pauseItem)
        menu.addItem(.separator())

        launchItem.target = self
        launchItem.state = LaunchAtLogin.isEnabled ? .on : .off
        menu.addItem(launchItem)

        let logItem = NSMenuItem(title: "打开日志", action: #selector(openLog), keyEquivalent: "")
        logItem.target = self
        menu.addItem(logItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func rebuildDisplayItems() {
        displayItems.forEach(menu.removeItem)
        displayItems = []

        let target = controller.targetDisplay()?.id
        var index = menu.index(of: displaysAnchor) + 1
        for display in Displays.active() {
            let item = NSMenuItem()
            item.representedObject = display.id
            let state = controller.displayStates[display.id]
            if state?.canChange == true, let value = state?.value {
                item.view = DisplaySliderView(
                    title: display.name,
                    isTarget: display.id == target,
                    value: value
                ) { [weak self] newValue in
                    self?.controller.setBrightness(newValue, for: display.id)
                }
            } else {
                item.title = "\(display.name)（\(state == nil ? "检测中…" : "无法调节")）"
                item.isEnabled = false
            }
            item.toolTip = state?.detail ?? "正在检测亮度控制能力"
            menu.insertItem(item, at: index)
            displayItems.append(item)
            index += 1
        }
    }

    private func updateDisplayItems() {
        let displays = Displays.active()
        guard displayItems.count == displays.count else { return rebuildDisplayItems() }
        for (item, display) in zip(displayItems, displays) {
            let state = controller.displayStates[display.id]
            guard item.representedObject as? CGDirectDisplayID == display.id,
                  (item.view is DisplaySliderView) == (state?.canChange == true)
            else { return rebuildDisplayItems() }
        }
        for (item, display) in zip(displayItems, displays) {
            let state = controller.displayStates[display.id]
            item.toolTip = state?.detail
            if let value = state?.value, let view = item.view as? DisplaySliderView {
                view.update(value: value)
            } else {
                item.title = "\(display.name)（\(state == nil ? "检测中…" : "无法调节")）"
            }
        }
    }

    private func apply(status: BrightnessController.Status) {
        let symbol: String
        switch status {
        case .running:
            statusLine.title = "运行中 · \(Self.title(for: controller.followMode))"
            symbol = "sun.max.fill"
        case .paused:
            statusLine.title = "已暂停 · 亮度键交给系统"
            symbol = "sun.min"
        case .needsPermission:
            statusLine.title = "需要「辅助功能」权限才能接管亮度键"
            symbol = "sun.max.trianglebadge.exclamationmark"
        }
        permissionItem.isHidden = status != .needsPermission
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        let image = (NSImage(systemSymbolName: symbol, accessibilityDescription: "FocusBright")
            ?? NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: "FocusBright"))?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    private func refreshFollowMenu() {
        let current = controller.followMode
        for item in followMenu.items {
            item.state = item.representedObject as? String == current.rawValue ? .on : .off
        }
    }

    private static func title(for mode: FollowMode) -> String {
        switch mode {
        case .focusedWindow: return "跟随焦点窗口所在屏幕"
        case .mouse: return "跟随鼠标所在屏幕"
        }
    }

    @objc private func selectFollowMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = FollowMode(rawValue: raw) else { return }
        controller.setFollowMode(mode)
        refreshFollowMenu()
        apply(status: controller.status)
    }

    @objc private func togglePause() {
        let paused = !controller.isPaused
        controller.setPaused(paused)
        pauseItem.state = paused ? .on : .off
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleLaunchAtLogin() {
        let enable = !LaunchAtLogin.isEnabled
        do {
            try LaunchAtLogin.set(enable)
            launchItem.state = LaunchAtLogin.isEnabled ? .on : .off
        } catch {
            RuntimeLog.shared.write("launch at login failed: \(error)")
            let alert = NSAlert()
            alert.messageText = "设置开机启动失败"
            alert.informativeText = "请把应用放到「应用程序」文件夹后再试。\n\(error.localizedDescription)"
            alert.runModal()
        }
    }

    @objc private func openLog() {
        NSWorkspace.shared.open(RuntimeLog.shared.fileURL)
    }

    @objc private func detectDisplays() {
        controller.refreshDisplays()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

extension StatusMenu: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        rebuildDisplayItems()
        controller.refreshBrightness()
        launchItem.state = LaunchAtLogin.isEnabled ? .on : .off
    }

    func menuWillOpen(_ menu: NSMenu) {
        if menu === self.menu { menuIsOpen = true }
    }

    func menuDidClose(_ menu: NSMenu) {
        if menu === self.menu { menuIsOpen = false }
    }
}

/// 菜单里一块屏的亮度滑条：上面屏幕名，下面滑条。亮度键当前会调的那块屏在名字后面标出来。
private final class DisplaySliderView: NSView {
    private let onChange: (Float) -> Void
    private let valueLabel = NSTextField(labelWithString: "")
    private var slider: NSSlider!
    private var lastInteraction = Date.distantPast

    init(title: String, isTarget: Bool, value: Float, onChange: @escaping (Float) -> Void) {
        self.onChange = onChange
        super.init(frame: NSRect(x: 0, y: 0, width: 280, height: 46))

        let name = NSTextField(labelWithString: isTarget ? "\(title)  ·  亮度键" : title)
        name.font = .menuFont(ofSize: 0)
        name.frame = NSRect(x: 20, y: 24, width: 200, height: 18)
        name.lineBreakMode = .byTruncatingTail
        addSubview(name)

        valueLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right
        valueLabel.frame = NSRect(x: 220, y: 24, width: 44, height: 18)
        addSubview(valueLabel)

        slider = NSSlider(value: Double(value), minValue: 0, maxValue: 1, target: self, action: #selector(sliderChanged(_:)))
        slider.isContinuous = true
        slider.controlSize = .small
        slider.frame = NSRect(x: 20, y: 4, width: 244, height: 18)
        addSubview(slider)
        updateLabel(value)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func sliderChanged(_ sender: NSSlider) {
        lastInteraction = Date()
        let value = Float(sender.doubleValue)
        updateLabel(value)
        onChange(value)
    }

    func update(value: Float) {
        // 拖动时保留鼠标位置，避免较早的硬件读回把滑块拉回去。
        guard Date().timeIntervalSince(lastInteraction) > 0.5 else { return }
        slider.floatValue = value
        updateLabel(value)
    }

    private func updateLabel(_ value: Float) {
        valueLabel.stringValue = BrightnessController.percent(value)
    }
}
