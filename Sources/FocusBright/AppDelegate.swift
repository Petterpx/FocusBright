import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = BrightnessController()
    private var statusMenu: StatusMenu?
    private var permissionSetup: PermissionSetupWindow?
    private var previousStatus: BrightnessController.Status?

    func applicationDidFinishLaunching(_ notification: Notification) {
        RuntimeLog.shared.write("launched")
        statusMenu = StatusMenu(controller: controller)
        permissionSetup = PermissionSetupWindow(controller: controller)
        statusMenu?.showPermissionSetup = { [weak self] in self?.permissionSetup?.show() }
        controller.statusDidChange = { [weak self] status in
            self?.apply(status: status)
        }
        controller.start()
        apply(status: controller.status)
    }

    private func apply(status: BrightnessController.Status) {
        statusMenu?.apply(status: status)
        permissionSetup?.update(status: status)
        let wasHealthy = previousStatus == .running || previousStatus == .paused
        let needsSetup = status == .needsPermission || status == .keyTapUnavailable
        if needsSetup && (previousStatus == nil || wasHealthy) {
            permissionSetup?.show()
        }
        previousStatus = status
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
        RuntimeLog.shared.write("terminated")
        RuntimeLog.shared.flush()
    }
}
