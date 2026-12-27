import AppKit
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
        let schema = Schema([
            KnownDevice.self,
            SpeedSample.self,
            NetworkEvent.self
        ])
        let configuration = ModelConfiguration("iNetworkStore", schema: schema)
        let modelContainer: ModelContainer
        do {
            modelContainer = try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Failed to initialize SwiftData ModelContainer: \(error)")
        }

        let networkStore = NetworkStore()
        networkStore.attachModelContext(modelContainer.mainContext)

        let controller = MainWindowController(store: networkStore, container: modelContainer)
        self.store = networkStore
        self.container = modelContainer
        self.windowController = controller

        NSApp.setActivationPolicy(.regular)
        controller.show()
        NotificationService.shared.requestPermissionIfAvailable()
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
