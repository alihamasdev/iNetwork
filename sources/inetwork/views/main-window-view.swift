import SwiftData
import SwiftUI

enum SidebarDestination: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case devices = "Devices"
    case diagnostics = "Diagnostics & Scan"
    case routerSettings = "Router Settings"
    case activity = "Activity Log"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .overview: "gauge.with.dots.needle.67percent"
        case .devices: "laptopcomputer.and.iphone"
        case .diagnostics: "dot.radiowaves.left.and.right"
        case .routerSettings: "wifi.router"
        case .activity: "clock.arrow.circlepath"
        }
    }
}

struct MainWindowView: View {
    @Environment(NetworkStore.self) private var store
    @Environment(\.modelContext) private var modelContext

    @State private var selection: SidebarDestination = .overview
    @State private var selectedDevice: KnownDevice?

    var body: some View {
        NavigationSplitView {
            List(SidebarDestination.allCases, selection: $selection) { item in
                Label(item.rawValue, systemImage: item.symbolName)
                    .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 185, ideal: 210)
            .safeAreaInset(edge: .bottom) {
                sidebarFooter
            }
        } detail: {
            Group {
                switch selection {
                case .overview:
                    DashboardView(
                        onSelectDevice: { selectedDevice = $0 },
                        onNavigateToDevices: { selection = .devices }
                    )
                case .devices:
                    DevicesListView(onSelectDevice: { selectedDevice = $0 })
                case .diagnostics:
                    DiagnosticsView(onSelectDevice: { selectedDevice = $0 })
                case .routerSettings:
                    RouterSettingsView()
                case .activity:
                    ActivityLogView()
                }
            }
        }
        .sheet(item: $selectedDevice) { device in
            DeviceDetailSheet(device: device)
        }
        .onAppear {
            store.attachModelContext(modelContext)
            NotificationService.shared.requestPermissionIfAvailable()
        }
        .frame(minWidth: 940, minHeight: 620)
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack(spacing: 6) {
                Circle()
                    .fill(store.overview.isConnected && store.connectionError == nil ? Color.green : Color.red)
                    .frame(width: 8, height: 8)
                Text(store.adapterKind == .mock ? "Demo Mode" : store.routerHost)
                    .font(.caption.weight(.medium))
                Spacer()
                Text("↓ \(NetworkFormatting.formatCompactSpeed(kbps: store.overview.totalDownloadKBps))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.blue)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
    }
}
