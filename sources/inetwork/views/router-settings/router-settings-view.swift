import SwiftUI

enum RouterSettingsTab: String, CaseIterable, Identifiable {
    case wifi = "Wi-Fi"
    case network = "WAN & LAN"
    case blacklist = "Blacklist"
    case system = "System & Connection"

    var id: String { rawValue }
}

struct RouterSettingsView: View {
    @State private var selectedTab: RouterSettingsTab = .wifi

    var body: some View {
        VStack(spacing: 0) {
            Picker("Settings Section", selection: $selectedTab) {
                ForEach(RouterSettingsTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()

            Group {
                switch selectedTab {
                case .wifi:
                    WifiSettingsView()
                case .network:
                    NetworkWanView()
                case .blacklist:
                    AccessControlView()
                case .system:
                    SystemSettingsView()
                }
            }
        }
        .navigationTitle("Router Settings")
    }
}
