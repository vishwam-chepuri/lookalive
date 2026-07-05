import Foundation
import ServiceManagement

/// Best-effort launch-at-login via SMAppService (macOS 13+).
///
/// For a locally ad-hoc-signed app this can be finicky (unstable code signature
/// across rebuilds, login-item approval), so callers should verify `isEnabled`
/// after toggling and fall back to guiding the user to System Settings.
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Returns true if the desired state was achieved.
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                // Unregister any registered item, including one still pending
                // user approval (.requiresApproval) — not only .enabled.
                if SMAppService.mainApp.status != .notRegistered {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            return isEnabled == enabled
        }
        return isEnabled == enabled
    }

    static func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
