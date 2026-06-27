import AppKit
import ServiceManagement

/// Launch-at-login via SMAppService.mainApp. Works for an ad-hoc-signed app as long
/// as it lives at a stable path (run.sh installs to ~/Applications/Mural.app).
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Drive only from a user action. Returns the resulting enabled state.
    @discardableResult
    static func setEnabled(_ on: Bool) -> Bool {
        do {
            if on {
                // If the user previously disabled it in System Settings, register() won't
                // re-enable it silently. Send them to the toggle instead.
                if SMAppService.mainApp.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                } else {
                    try SMAppService.mainApp.register()
                }
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Mural: login item \(on ? "register" : "unregister") failed: \(error)")
        }
        return isEnabled
    }
}
