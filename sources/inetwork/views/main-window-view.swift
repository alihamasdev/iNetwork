import Observation
import SwiftData
import SwiftUI

enum SidebarDestination: String, CaseIterable, Identifiable {
    case status = "Status"
    case devices = "Devices"
    case currentUsage = "Current Usage"
    case savedDevices = "Saved Devices"
    case staticIP = "Static IP"
    case portForwarding = "Port Forwarding"
    case wireless = "Wireless"
    case settings = "Settings"

    var id: String { rawValue }

    static var primaryRoutes: [SidebarDestination] {
        [.status, .devices, .currentUsage, .staticIP, .portForwarding, .wireless]
    }

    var symbolName: String {
        switch self {
        case .status: "network"
        case .devices: "laptopcomputer.and.iphone"
        case .currentUsage: "chart.bar.fill"
        case .savedDevices: "bookmark"
        case .staticIP: "pin.fill"
        case .portForwarding: "arrow.left.arrow.right"
        case .wireless: "wifi"
        case .settings: "gearshape"
        }
    }

    var tileTint: Color? {
        switch self {
        case .status: .green
        case .devices: .blue
        case .currentUsage: .purple
        case .savedDevices: nil
        case .staticIP: .indigo
        case .portForwarding: .teal
        case .wireless: .orange
        case .settings: nil
        }
    }
}

@Observable
@MainActor
final class NavigationModel {
    private(set) var selection: SidebarDestination = .status
    private var history: [SidebarDestination] = [.status]
    private var historyIndex: Int = 0
    var deviceSearchText: String = ""
    var currentUsageSearchText: String = ""
    var savedDeviceSearchText: String = ""
    var staticIPSearchText: String = ""
    var portForwardingSearchText: String = ""
    var isPresentingAddStaticIP: Bool = false
    var isPresentingAddPortForwarding: Bool = false
    var onChange: (() -> Void)?

    var canGoBack: Bool { historyIndex > 0 }
    var canGoForward: Bool { historyIndex < history.count - 1 }

    func navigate(to destination: SidebarDestination) {
        guard destination != selection else { return }
        if historyIndex < history.count - 1 {
            history.removeSubrange((historyIndex + 1)...)
        }
        history.append(destination)
        historyIndex = history.count - 1
        selection = destination
        onChange?()
    }

    func goBack() {
        guard canGoBack else { return }
        historyIndex -= 1
        selection = history[historyIndex]
        onChange?()
    }

    func goForward() {
        guard canGoForward else { return }
        historyIndex += 1
        selection = history[historyIndex]
        onChange?()
    }
}

struct SidebarView: View {
    @Environment(NetworkStore.self) private var store
    @Bindable var navModel: NavigationModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 4) {
                ForEach(SidebarDestination.primaryRoutes) { route in
                    SidebarRowView(
                        route: route,
                        isSelected: navModel.selection == route || (route == .devices && navModel.selection == .savedDevices),
                        badgeCount: route == .devices ? store.overview.onlineCount : 0
                    ) {
                        navModel.navigate(to: route)
                    }
                }
            }
            .padding(.top, 10)
            .padding(.horizontal, 10)

            Spacer()

            VStack(spacing: 4) {
                SidebarRowView(
                    route: .settings,
                    isSelected: navModel.selection == .settings,
                    badgeCount: 0
                ) {
                    navModel.navigate(to: .settings)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SidebarRowView: View {
    let route: SidebarDestination
    let isSelected: Bool
    let badgeCount: Int
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ZStack {
                    if let tint = route.tileTint {
                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                            .fill(tint.gradient)
                    } else {
                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    }
                    Image(systemName: route.symbolName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(route.tileTint == nil ? Color.primary : Color.white)
                }
                .frame(width: 20, height: 20)

                Text(route.rawValue)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(.primary)

                Spacer()

                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(backgroundColor)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(NoDimButtonStyle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private var backgroundColor: Color {
        if isSelected {
            return Color.primary.opacity(0.14)
        }
        if hovering {
            return Color.primary.opacity(0.06)
        }
        return Color.clear
    }
}

private struct NoDimButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

struct MainDetailView: View {
    @Environment(NetworkStore.self) private var store
    @Bindable var navModel: NavigationModel

    @State private var selectedDevice: KnownDevice?
    @State private var adminPasswordDraft: String = ""

    var body: some View {
        Group {
            if navModel.selection != .settings && navModel.selection != .currentUsage && store.compatibility != .supportedTenda {
                UnsupportedRouterView(
                    compatibility: store.compatibility,
                    isChecking: store.isCheckingCompatibility
                ) {
                    Task { await store.recheckCompatibility() }
                }
            } else {
                switch navModel.selection {
                case .status:
                    DashboardView(
                        onSelectDevice: { selectedDevice = $0 },
                        onNavigateToDevices: { navModel.navigate(to: .devices) }
                    )
                case .devices:
                    DevicesListView(
                        searchText: $navModel.deviceSearchText,
                        onSelectDevice: { selectedDevice = $0 }
                    )
                case .currentUsage:
                    DeviceUsageView(
                        searchText: $navModel.currentUsageSearchText
                    )
                case .savedDevices:
                    SavedDevicesView(
                        searchText: $navModel.savedDeviceSearchText,
                        onSelectDevice: { selectedDevice = $0 }
                    )
                case .staticIP:
                    StaticIPView(
                        searchText: $navModel.staticIPSearchText,
                        onSelectDevice: { selectedDevice = $0 }
                    )
                case .portForwarding:
                    PortForwardingView(
                        searchText: $navModel.portForwardingSearchText
                    )
                case .wireless:
                    WifiSettingsView()
                case .settings:
                    SettingsView()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(item: $selectedDevice) { device in
            DeviceDetailSheet(device: device)
        }
        .sheet(isPresented: $navModel.isPresentingAddStaticIP) {
            AddStaticIPSheet()
        }
        .sheet(isPresented: $navModel.isPresentingAddPortForwarding) {
            AddPortForwardingSheet()
        }
        .sheet(isPresented: Binding(
            get: { store.requiresAdminPasswordPrompt },
            set: { store.requiresAdminPasswordPrompt = $0 }
        )) {
            adminPasswordSheet
        }
    }

    private var adminPasswordSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield.fill")
                    .font(.title2)
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Router Password Required")
                        .font(.headline)
                    Text("Enter the admin password for \(store.routerHost).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            AppSecureField("Admin Password", text: $adminPasswordDraft, alignment: .leading, showRevealToggle: true)

            HStack {
                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.appButton(.secondary))

                Spacer()

                Button("Connect") {
                    let pwd = adminPasswordDraft
                    adminPasswordDraft = ""
                    store.updateConnectionSettings(host: store.routerHost, password: pwd)
                }
                .buttonStyle(.appButton(.primary))
                .keyboardShortcut(.defaultAction)
                .disabled(adminPasswordDraft.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
        .interactiveDismissDisabled(true)
    }
}
