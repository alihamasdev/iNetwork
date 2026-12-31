import Foundation
import ServiceManagement

/// Manages the bundled macOS SMAppService LaunchAgent (`Contents/Library/LaunchAgents/com.inetwork.macos.monitor.plist`)
/// so System Settings -> Login Items & Extensions displays "iNetwork" with the real app icon,
/// and iNetwork can detect when the user manually turns off Allow in the Background.
@MainActor
enum BackgroundMonitorService {
    static let plistName = "com.inetwork.macos.monitor.plist"
    private static let legacyLabel = "com.inetwork.macos.monitor"

    private static var service: SMAppService {
        SMAppService.agent(plistName: plistName)
    }

    private static var isRunningInAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    static var isDisabledInSystemSettings: Bool {
        guard isRunningInAppBundle else { return false }
        return service.status == .requiresApproval
    }

    static var isEnabledInSystemSettings: Bool {
        guard isRunningInAppBundle else { return false }
        return service.status == .enabled
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    static func sync(enabled: Bool, intervalSeconds: Int) {
        cleanupLegacyUserLaunchAgent()
        guard isRunningInAppBundle else { return }

        if enabled {
            if service.status != .enabled {
                try? service.register()
            }
        } else {
            // Only unregister if actively enabled; if .requiresApproval, keep the entry
            // visible in System Settings so the user can re-enable it there.
            if service.status == .enabled {
                try? service.unregister()
            }
        }
    }

    /// Removes the older loose `~/Library/LaunchAgents/com.inetwork.macos.monitor.plist`
    /// so the unbundled developer-name entry disappears from System Settings.
    private static func cleanupLegacyUserLaunchAgent() {
        let legacyURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(legacyLabel).plist")
        guard FileManager.default.fileExists(atPath: legacyURL.path) else { return }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["bootout", "gui/\(getuid())", legacyURL.path]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try? process.run()
        process.waitUntilExit()

        try? FileManager.default.removeItem(at: legacyURL)
    }
}

/// Manages macOS "Open at Login" (`SMAppService.mainApp`) so iNetwork appears natively
/// under System Settings -> General -> Login Items & Extensions.
@MainActor
enum LaunchAtLoginService {
    private static let initializedKey = "hasInitializedLaunchAtLogin"

    private static var isRunningInAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    static var isEnabled: Bool {
        guard isRunningInAppBundle else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    /// Registers Open at Login by default on first launch, without overriding the user's choice later.
    static func registerDefaultOnFirstLaunchIfNeeded() {
        guard isRunningInAppBundle else { return }
        guard !UserDefaults.standard.bool(forKey: initializedKey) else { return }
        UserDefaults.standard.set(true, forKey: initializedKey)
        if SMAppService.mainApp.status != .enabled {
            try? SMAppService.mainApp.register()
        }
    }

    static func setEnabled(_ enabled: Bool) throws {
        guard isRunningInAppBundle else { return }
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            do {
                try SMAppService.mainApp.unregister()
            } catch {
                // If already unregistered, treat as success.
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    throw error
                }
            }
        }
    }
}
