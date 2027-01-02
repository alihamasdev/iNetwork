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
    case internet = "Internet"
    case routerManagement = "Administration"
    case settings = "Settings"

    var id: String { rawValue }

    static var routeGroups: [[SidebarDestination]] {
        [
            [.status, .devices, .currentUsage],
            [.staticIP, .portForwarding],
            [.wireless, .internet, .routerManagement]
        ]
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
        case .internet: "cloud.fill"
        case .routerManagement: "wrench.and.screwdriver.fill"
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
        case .internet: .mint
        case .routerManagement: .gray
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

private enum SidebarListFocus: Hashable {
    case primary
    case settings
}

struct SidebarView: View {
    @Environment(NetworkStore.self) private var store
    @Bindable var navModel: NavigationModel
    @FocusState private var focusedList: SidebarListFocus?

    private var sidebarSelection: Binding<SidebarDestination?> {
        Binding(
            get: {
                navModel.selection == .savedDevices ? .devices : navModel.selection
            },
            set: { newSelection in
                if let newSelection {
                    navModel.navigate(to: newSelection)
                }
            }
        )
    }

    private var visibleRouteGroups: [[SidebarDestination]] {
        let hideInternet = store.wifiRelayMode != .disabled
        return SidebarDestination.routeGroups.map { group in
            hideInternet ? group.filter { $0 != .internet } : group
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            List(selection: sidebarSelection) {
                ForEach(visibleRouteGroups, id: \.self) { group in
                    Section {
                        ForEach(group, id: \.self) { route in
                            SidebarRowContent(route: route)
                                .tag(route)
                                .badge(route == .devices ? store.overview.onlineCount : 0)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .focused($focusedList, equals: .primary)

            List(selection: sidebarSelection) {
                ForEach([SidebarDestination.settings], id: \.self) { route in
                    SidebarRowContent(route: route)
                        .tag(route)
                }
            }
            .listStyle(.sidebar)
            .scrollDisabled(true)
            .frame(height: 44)
            .padding(.bottom, 6)
            .focused($focusedList, equals: .settings)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            syncSidebarFocus(for: navModel.selection)
        }
        .onChange(of: navModel.selection) { _, newSelection in
            syncSidebarFocus(for: newSelection)
        }
        .onChange(of: store.wifiRelayMode) { _, newMode in
            if newMode != .disabled && navModel.selection == .internet {
                navModel.navigate(to: .status)
            }
        }
    }

    private func syncSidebarFocus(for destination: SidebarDestination) {
        let target: SidebarListFocus = (destination == .settings) ? .settings : .primary
        Task {
            focusedList = target
        }
    }
}

private struct SidebarRowContent: View {
    let route: SidebarDestination

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                if let tint = route.tileTint {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(tint.gradient)
                } else {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                }
                Image(systemName: route.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(route.tileTint == nil ? Color.primary : Color.white)
            }
            .frame(width: 20, height: 20)

            Text(route.rawValue)
                .font(.system(size: 13))
                .lineLimit(1)
        }
    }
}

struct MainDetailView: View {
    @Environment(NetworkStore.self) private var store
    @Bindable var navModel: NavigationModel

    @State private var selectedDevice: KnownDevice?
    @State private var adminPasswordDraft: String = ""

    private func isSupportedInCurrentRelayMode(_ destination: SidebarDestination) -> Bool {
        if destination == .internet {
            return store.wifiRelayMode == .disabled
        }
        // When a bridged repeater/AP is detected via tendawifi.com, router-level pages
        // continue targeting the parent router (default gateway), while Wireless & Administration
        // target the bridged repeater directly.
        if store.isBridgedRepeaterActive {
            return true
        }
        switch destination {
        case .status:
            return store.wifiRelayMode != .ap
        case .devices, .savedDevices, .staticIP, .portForwarding:
            return store.wifiRelayMode != .universalRepeater && store.wifiRelayMode != .ap
        case .internet:
            return store.wifiRelayMode == .disabled
        case .currentUsage, .wireless, .routerManagement, .settings:
            return true
        }
    }

    var body: some View {
        Group {
            if navModel.selection != .settings && navModel.selection != .currentUsage && store.compatibility != .supportedTenda {
                UnsupportedRouterView(
                    compatibility: store.compatibility,
                    isChecking: store.isCheckingCompatibility
                ) {
                    Task { await store.recheckCompatibility() }
                }
            } else if !isSupportedInCurrentRelayMode(navModel.selection) {
                RelayModeUnsupportedView(
                    featureName: navModel.selection.rawValue,
                    mode: store.wifiRelayMode,
                    parentGatewayIP: store.parentGatewayIP,
                    onConnectParent: { store.resetToDetectedGateway() }
                )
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
                case .internet:
                    InternetSettingsView()
                case .routerManagement:
                    RouterManagementView()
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
        .sheet(isPresented: Binding(
            get: { store.quickSetupURL != nil },
            set: { if !$0 { store.quickSetupURL = nil } }
        )) {
            quickSetupSheet
        }
    }

    private var quickSetupSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "safari.fill")
                    .font(.title2)
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Router Setup Required")
                        .font(.headline)
                    Text("Your router at \(store.routerHost) hasn’t finished initial setup. We opened Quick Setup in your browser—complete it there, then come back to iNetwork.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack {
                UI.Button("Quit") {
                    NSApp.terminate(nil)
                }

                Spacer()

                if let url = store.quickSetupURL {
                    UI.Button("Open Setup Page") {
                        NSWorkspace.shared.open(url)
                    }
                }

                UI.Button("Retry", variant: .prominent) {
                    Task { await store.refreshNow() }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .interactiveDismissDisabled(true)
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

            UI.Input("Admin Password", text: $adminPasswordDraft, kind: .password, alignment: .leading)

            HStack {
                UI.Button("Quit") {
                    NSApp.terminate(nil)
                }

                Spacer()

                UI.Button("Connect", variant: .prominent, isDisabled: adminPasswordDraft.isEmpty) {
                    let pwd = adminPasswordDraft
                    adminPasswordDraft = ""
                    store.updateConnectionSettings(host: store.routerHost, password: pwd)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
        .interactiveDismissDisabled(true)
    }
}
