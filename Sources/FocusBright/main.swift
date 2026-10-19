import AppKit
import FocusBrightCore
import Foundation

if CommandLine.arguments.contains("--probe") {
    print("DisplayServices available: \(DisplayBrightness.isAvailable)")
    print("displays:")
    for d in Displays.active() {
        let value = DisplayBrightness.get(d.id).map(BrightnessController.percent) ?? "n/a"
        print("  [\(d.id)] \(d.name)  builtin=\(d.isBuiltin)  canChange=\(DisplayBrightness.canChange(d.id))  brightness=\(value)  frame=\(d.frame)")
    }
    print("probing focus for 8s (500ms)...")
    let controller = BrightnessController()
    let end = Date().addingTimeInterval(8)
    var last = ""
    while Date() < end {
        let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
        let window = FocusLocator.frontmostWindowFrame().map { "\($0)" } ?? "none"
        let target = controller.targetDisplay().map { "\($0.name)" } ?? "none"
        let line = "front=\(app)  window=\(window)  mouse=\(FocusLocator.mouseLocation())  target=\(target)"
        if line != last {
            print(line)
            last = line
        }
        // 让 NSWorkspace 收到前台应用切换的通知
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
