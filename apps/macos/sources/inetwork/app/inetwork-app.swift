import AppKit
import CoreServices
import SwiftData
import SwiftUI

@main
struct INetworkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    appDelegate.openSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: NetworkStore?
    private var container: ModelContainer?
    private var windowController: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--background-check") {
            runHeadlessBackgroundCheck()
            return
        }

        let modelContainer = makeSharedContainer()
        let networkStore = NetworkStore()
        networkStore.attachModelContext(modelContainer.mainContext)
        networkStore.syncBackgroundAgent()
        networkStore.syncBackgroundApprovalStatus()
        LaunchAtLoginService.registerDefaultOnFirstLaunchIfNeeded()

        let controller = MainWindowController(store: networkStore, container: modelContainer)
        self.store = networkStore
        self.container = modelContainer
        self.windowController = controller

        NSApp.setActivationPolicy(.regular)
        if Bundle.main.bundleURL.pathExtension == "app" {
            LSRegisterURL(Bundle.main.bundleURL as CFURL, true)
        }
        controller.show()
        NotificationService.shared.requestPermissionIfAvailable()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        store?.syncBackgroundApprovalStatus()
    }

    func openSettings() {
        windowController?.openSettings()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            windowController?.show()
        }
        return true
    }

    private func makeSharedContainer() -> ModelContainer {
        let schema = Schema([
            KnownDevice.self,
            SpeedSample.self,
            NetworkEvent.self
        ])
        let configuration = ModelConfiguration("iNetworkStore", schema: schema)
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Failed to initialize SwiftData ModelContainer: \(error)")
        }
    }

    /// Headless one-shot check invoked by macOS LaunchAgent after `⌘Q` (zero Dock icon, zero window).
    private func runHeadlessBackgroundCheck() {
        NSApp.setActivationPolicy(.prohibited)

        // If the main GUI iNetwork app is already running, let it handle alerts and exit immediately.
        let runningInstances = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "com.inetwork.macos")
        if runningInstances.count > 1 {
            NSApp.terminate(nil)
            return
        }

        let alertsEnabled = UserDefaults.standard.object(forKey: "notifyOnUnknownDevice") as? Bool ?? true
        guard alertsEnabled else {
            NSApp.terminate(nil)
            return
        }

        // Respect user's configured Background Check interval (30s..180s)
        let configuredInterval = min(180, max(30, UserDefaults.standard.integer(forKey: "backgroundPollingInterval")))
        let lastCheck = UserDefaults.standard.double(forKey: "lastBackgroundCheckAt")
        let now = Date.now.timeIntervalSince1970
        if lastCheck > 0 && (now - lastCheck) < Double(configuredInterval - 2) {
            NSApp.terminate(nil)
            return
        }
        UserDefaults.standard.set(now, forKey: "lastBackgroundCheckAt")

        Task { @MainActor in
            let container = makeSharedContainer()
            let context = container.mainContext

            guard let gateway = GatewayDiscoveryService.detectDefaultGateway(), !gateway.isEmpty else {
                NSApp.terminate(nil)
                return
            }

            let savedPassword = KeychainService.loadPassword(account: gateway)
            let adapter = TendaRouterAdapter(host: gateway, password: savedPassword)

            if let snapshot = try? await adapter.fetchQos() {
                let existing = (try? context.fetch(FetchDescriptor<KnownDevice>())) ?? []
                let knownMACs = Set(existing.map(\.macAddress))

                for live in snapshot.onlineDevices where !knownMACs.contains(live.macAddress) {
                    let vendor = OuiVendorService.shared.lookupVendor(mac: live.macAddress)
                    let model = OuiVendorService.shared.inferModel(
                        hostname: live.routerHostname,
                        vendor: vendor,
                        isThisMac: live.isThisMac
                    )
                    let category = OuiVendorService.shared.guessCategory(
                        hostname: live.routerHostname,
                        vendor: vendor,
                        isThisMac: live.isThisMac
                    )
                    let newDevice = KnownDevice(
                        macAddress: live.macAddress,
                        customName: nil,
                        lastRouterHostname: live.routerHostname,
                        lastIPAddress: live.ipAddress,
                        vendorName: vendor,
                        category: category,
                        deviceModel: model,
                        isTrusted: live.isThisMac,
                        savedDownloadLimitKBps: live.downloadLimitKBps,
                        savedUploadLimitKBps: live.uploadLimitKBps,
                        isBlocked: live.isBlocked,
                        firstSeenAt: snapshot.fetchedAt,
                        lastSeenAt: snapshot.fetchedAt
                    )
                    context.insert(newDevice)

                    if !newDevice.isTrusted {
                        await NotificationService.shared.deliverImmediateBackgroundAlert(
                            name: newDevice.displayName,
                            ip: live.ipAddress,
                            mac: live.macAddress
                        )
                    }
                }
                try? context.save()
            }

            // Brief pause so UNUserNotificationCenter finishes handing off the notification before exit
            try? await Task.sleep(for: .milliseconds(350))
            NSApp.terminate(nil)
        }
    }
}
