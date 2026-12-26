import SwiftData
import SwiftUI

@main
struct INetworkApp: App {
    @State private var store = NetworkStore()
    private let sharedContainer: ModelContainer

    init() {
        let schema = Schema([
            KnownDevice.self,
            SpeedSample.self,
            NetworkEvent.self
        ])
        let configuration = ModelConfiguration("iNetworkStore", schema: schema)
        do {
            self.sharedContainer = try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Failed to initialize SwiftData ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup("iNetwork", id: "main-window") {
            MainWindowView()
                .environment(store)
        }
        .modelContainer(sharedContainer)
        .defaultSize(width: 1120, height: 740)

        MenuBarExtra {
            MenuBarPopoverView()
                .environment(store)
                .modelContainer(sharedContainer)
        } label: {
            MenuBarLabelView()
                .environment(store)
        }
        .menuBarExtraStyle(.window)
    }
}
