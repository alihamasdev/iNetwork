import AppKit
import CoreServices
import Dispatch
import SwiftData
import SwiftUI

@main
enum INetworkEntryPoint {
    static func main() {
        if CommandLine.arguments.contains("--background-check") {
            runHeadlessBackgroundCheck()
            return
        }
        INetworkApp.main()
    }

    /// Headless one-shot check invoked by macOS LaunchAgent (`com.inetwork.macos.monitor`).
    /// Runs before `INetworkApp.main()` / `NSApplication` initializes so macOS never connects to
    /// WindowServer or flashes a transient Dock icon every 30 seconds.
    private static func runHeadlessBackgroundCheck() {
        // If the main GUI iNetwork app is already running, let it handle alerts and exit immediately.
        let bundleID = Bundle.main.bundleIdentifier ?? "com.inetwork.macos"
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let hasRunningGUI = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID)
            .contains { $0.processIdentifier != currentPID }
        if hasRunningGUI {
            return
        }

        let alertsEnabled = UserDefaults.standard.object(forKey: "notifyOnUnknownDevice") as? Bool ?? true
        guard alertsEnabled else {
            return
        }

        // Respect user's configured Background Check interval (60s..210s)
        let configuredInterval = min(210, max(60, UserDefaults.standard.integer(forKey: "backgroundPollingInterval")))
        let lastCheck = UserDefaults.standard.double(forKey: "lastBackgroundCheckAt")
        let now = Date.now.timeIntervalSince1970
        if lastCheck > 0 && (now - lastCheck) < Double(configuredInterval - 2) {
            return
        }
        UserDefaults.standard.set(now, forKey: "lastBackgroundCheckAt")

        Task { @MainActor in
            await performBackgroundCheck()
            exit(0)
        }
        dispatchMain()
    }

    private static func performBackgroundCheck() async {
        let container = makeSharedContainer()
        let context = container.mainContext

        guard let gateway = GatewayDiscoveryService.detectDefaultGateway(), !gateway.isEmpty else {
            return
        }

        let gatewayMAC = RouterFingerprintService.lookupGatewayMAC(for: gateway)
        let savedPassword = KeychainService.loadPassword(account: gateway)
        let adapter = TendaRouterAdapter(host: gateway, password: savedPassword)

        if let snapshot = try? await adapter.fetchQos() {
            let existing = (try? context.fetch(FetchDescriptor<KnownDevice>())) ?? []
            let byMAC = Dictionary(uniqueKeysWithValues: existing.map { ($0.macAddress, $0) })

            for live in snapshot.onlineDevices {
                if let known = byMAC[live.macAddress] {
                    known.addGatewayMAC(gatewayMAC)
                    continue
                }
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
                    lastSeenAt: snapshot.fetchedAt,
                    routerGatewayMAC: gatewayMAC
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
    }

    static func makeSharedContainer() -> ModelContainer {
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
}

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
        let modelContainer = INetworkEntryPoint.makeSharedContainer()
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
}
