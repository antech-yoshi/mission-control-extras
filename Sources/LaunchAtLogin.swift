import Foundation
import ServiceManagement

/// "Open at Login" through the system's Login Items (System Settings › General › Login Items).
enum LaunchAtLogin {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    static var isEnabled: Bool { status == .enabled }

    /// The user has to approve the login item in System Settings.
    static var needsApproval: Bool { status == .requiresApproval }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                if status != .enabled { try SMAppService.mainApp.register() }
            } else {
                if status == .enabled || status == .requiresApproval { try SMAppService.mainApp.unregister() }
            }
            Log.info("open at login \(enabled ? "on" : "off") -> status \(status.rawValue)")
            return true
        } catch {
            Log.error("open at login \(enabled ? "on" : "off") failed: \(error.localizedDescription)")
            return false
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
