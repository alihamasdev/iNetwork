import SwiftData
import SwiftUI

@main
struct INetworkApp: App {
    @State private var store = NetworkStore()

    var body: some Scene {
        WindowGroup("iNetwork", id: "main-window") {
            MainWindowView()
                .environment(store)
        }
        .modelContainer(for: [KnownDevice.self, SpeedSample.self, NetworkEvent.self])
        .defaultSize(width: 1120, height: 740)
    }
}
