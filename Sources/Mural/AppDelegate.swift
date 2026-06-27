import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: AppController!
    private var statusController: StatusItemController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // menu-bar only, no Dock icon

        let controller = AppController()
        let statusController = StatusItemController(app: controller)
        controller.onRequestOpenLibrary = { [weak statusController] in
            statusController?.openLibrary()
        }
        self.controller = controller
        self.statusController = statusController

        // Keep the login item in sync with the saved preference, only if it drifted.
        if controller.settings.launchAtLogin != LoginItem.isEnabled {
            controller.setLaunchAtLogin(controller.settings.launchAtLogin)
        }

        // First run with an empty library: pop the library so the user can add something.
        if controller.wallpapers.isEmpty {
            controller.onRequestOpenLibrary?()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.teardown()
    }
}
