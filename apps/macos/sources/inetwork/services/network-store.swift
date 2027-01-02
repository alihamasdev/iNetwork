import AppKit
import Foundation
import Network
import Observation
import SwiftData

struct LiveSpeedPoint: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let downloadKBps: Double
    let uploadKBps: Double
}

struct MergedDevice: Identifiable {
    var id: String { macAddress }
    let macAddress: String
    let known: KnownDevice
    let live: LiveDevice?

    var isOnline: Bool { live != nil && !(live?.isBlocked ?? false) }
    var isBlocked: Bool { live?.isBlocked ?? known.isBlocked }
    var displayName: String { known.displayName }
    var ipAddress: String {
        if let liveIP = live?.ipAddress, !liveIP.isEmpty {
            return liveIP
        }
        return known.lastIPAddress
    }
    var downloadSpeedKBps: Double { live?.downloadSpeedKBps ?? 0 }
    var uploadSpeedKBps: Double { live?.uploadSpeedKBps ?? 0 }
    var activeDownloadLimitKBps: Int { live?.downloadLimitKBps ?? known.savedDownloadLimitKBps }
    var activeUploadLimitKBps: Int { live?.uploadLimitKBps ?? known.savedUploadLimitKBps }
    var isThisMac: Bool { live?.isThisMac ?? false }
}

@Observable
@MainActor
final class NetworkStore {
    var routerHost: String
    private(set) var isUsingCustomHost: Bool
    var pollingInterval: TimeInterval = {
        let saved = UserDefaults.standard.double(forKey: "livePollingInterval")
        return saved >= 1.0 && saved <= 5.0 ? saved : 2.0
    }() {
        didSet {
            UserDefaults.standard.set(pollingInterval, forKey: "livePollingInterval")
            startPolling()
            syncDeviceUsageMonitor()
        }
    }

    var backgroundPollingInterval: Int = {
        let saved = UserDefaults.standard.integer(forKey: "backgroundPollingInterval")
        let valid = [60, 90, 120, 150, 180, 210]
        if valid.contains(saved) { return saved }
        if saved > 210 { return 210 }
        return 60
    }() {
        didSet {
            UserDefaults.standard.set(backgroundPollingInterval, forKey: "backgroundPollingInterval")
            syncBackgroundAgent()
            startQosPolling()
        }
    }

    var notifyOnUnknownDevice: Bool = UserDefaults.standard.object(forKey: "notifyOnUnknownDevice") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(notifyOnUnknownDevice, forKey: "notifyOnUnknownDevice")
            syncBackgroundAgent()
            startQosPolling()
        }
    }

    private(set) var isBackgroundDisabledInSystemSettings: Bool = BackgroundMonitorService.isDisabledInSystemSettings

    var showStaticIPPin: Bool = UserDefaults.standard.object(forKey: "showStaticIPPin") as? Bool ?? false {
        didSet {
            UserDefaults.standard.set(showStaticIPPin, forKey: "showStaticIPPin")
        }
    }

    var speedUnit: SpeedUnit = {
        if let raw = UserDefaults.standard.string(forKey: "speedUnit"),
           let parsed = SpeedUnit(rawValue: raw) {
            return parsed
        }
        return .mixed
    }() {
        didSet {
            UserDefaults.standard.set(speedUnit.rawValue, forKey: "speedUnit")
        }
    }

    var onStaticIPCountChange: (() -> Void)?
    var onPortForwardingCountChange: (() -> Void)?
    var onRemoteAccessStateChange: (() -> Void)?

    private(set) var isWindowOpen: Bool = true
    private(set) var activeDestination: SidebarDestination = .status
    var requiresAdminPasswordPrompt: Bool = false
    var quickSetupURL: URL?
    private var didAutoOpenQuickSetupForURL: URL?

    private(set) var overview: RouterOverview = .empty
    private(set) var liveDevicesByMAC: [String: LiveDevice] = [:]
    private(set) var staticIPReservations: [StaticIPReservation] = []
    private(set) var staticIPByMAC: [String: StaticIPReservation] = [:]
    private(set) var portForwardingRules: [PortForwardingRule] = []
    private(set) var remoteAccessSettings: RemoteAccessSettings?
    private(set) var isLoadingRemoteAccess: Bool = false
    private(set) var isTogglingRemoteAccess: Bool = false
    private(set) var isSavingRemoteAccess: Bool = false
    var remoteAccessError: String?
    private(set) var dhcpPool: DhcpPoolConfig = .defaultTenda
    private(set) var liveSpeedHistory: [LiveSpeedPoint] = []
    private(set) var lastUpdatedAt: Date?
    private(set) var isRefreshingStatus: Bool = false
    private(set) var isRefreshingQos: Bool = false
    private(set) var isRefreshingStaticIPs: Bool = false
    private(set) var isRefreshingPortForwarding: Bool = false
    var isRefreshing: Bool { isRefreshingStatus || isRefreshingQos || isRefreshingStaticIPs || isRefreshingPortForwarding }
    private(set) var connectionError: String?
    private(set) var statusBanner: String?
    private(set) var compatibility: RouterCompatibility = .supportedTenda
    private(set) var isCheckingCompatibility: Bool = false
    let deviceUsageMonitor = DeviceUsageMonitor()

    private var modelContext: ModelContext?
    private var tendaAdapter: TendaRouterAdapter
    private var statusPollingTask: Task<Void, Never>?
    private var qosPollingTask: Task<Void, Never>?
    private let pathMonitor = NWPathMonitor()
    private let pathQueue = DispatchQueue(label: "com.inetwork.path-monitor")
    private var previousOnlineMACs: Set<String> = []
    private var hasCompletedInitialPoll = false
    private var hasVerifiedLoginPasswordState = false
    private var hasLoadedInitialStaticIPs = false
    private var wasDisconnected = false
    private var lastAutoRestoreAttempt: [String: Date] = [:]
    private struct OptimisticLimitOverride {
        let downloadKBps: Int
        let uploadKBps: Int
        let token: UUID
    }
    private var pendingLimitOverrides: [String: OptimisticLimitOverride] = [:]
    private(set) var currentGatewayMAC: String?
    private var isCurrentGatewayVerifiedSupported = false
    private var consecutiveFailureCount = 0

    var activeAdapter: any RouterAdapter {
        tendaAdapter
    }

    init() {
        let useCustom = UserDefaults.standard.bool(forKey: "useCustomRouterHost")
        let savedHost = UserDefaults.standard.string(forKey: "routerHost")
        let detectedGateway = GatewayDiscoveryService.detectDefaultGateway()
        let resolvedHost: String
        if useCustom, let savedHost, !savedHost.isEmpty {
            resolvedHost = savedHost
            self.isUsingCustomHost = true
        } else {
            resolvedHost = detectedGateway ?? AppConfig.defaultRouterHost
            self.isUsingCustomHost = false
        }
        self.routerHost = resolvedHost
        let savedPassword = KeychainService.loadPassword(account: resolvedHost)
        self.tendaAdapter = TendaRouterAdapter(host: resolvedHost, password: savedPassword)

        if let detected = detectedGateway, !detected.isEmpty {
            let mac = RouterFingerprintService.lookupGatewayMAC(for: resolvedHost)
            self.currentGatewayMAC = mac
            applyCachedCompatibility(forHost: resolvedHost, gatewayMAC: mac)
        } else if !isUsingCustomHost {
            self.compatibility = .offline
        }

        startNetworkPathMonitor()
    }

    private func applyCachedCompatibility(forHost host: String, gatewayMAC: String?) {
        consecutiveFailureCount = 0
        quickSetupURL = nil
        didAutoOpenQuickSetupForURL = nil
        guard let mac = gatewayMAC, let cached = RouterCompatibilityCache.load(mac: mac) else {
            isCurrentGatewayVerifiedSupported = false
            compatibility = .supportedTenda
            return
        }

        switch cached.kind {
        case .supportedTenda:
            isCurrentGatewayVerifiedSupported = true
            compatibility = .supportedTenda
        case .unsupportedRouter, .mobileHotspot:
            isCurrentGatewayVerifiedSupported = false
            compatibility = RouterCompatibilityCache.toCompatibility(cached, gatewayIP: host)
            Task { [weak self] in
                await self?.quietRecheckUnsupported(host: host, mac: mac)
            }
        }
    }

    /// Performs a single quiet probe when reconnecting to a previously-unsupported router MAC
    /// in case firmware/support changed, without flashing errors or starting fast polling.
    private func quietRecheckUnsupported(host: String, mac: String) async {
        await tendaAdapter.configure(host: host, password: KeychainService.loadPassword(account: host))
        guard let snapshot = try? await activeAdapter.fetchStatus() else { return }
        guard routerHost == host else { return }

        RouterCompatibilityCache.save(.supportedTenda, forMAC: mac)
        currentGatewayMAC = mac
        isCurrentGatewayVerifiedSupported = true
        consecutiveFailureCount = 0
        quickSetupURL = nil
        didAutoOpenQuickSetupForURL = nil
        compatibility = .supportedTenda
        connectionError = nil
        processStatusSnapshot(snapshot)
        startPolling()
    }

    private func startNetworkPathMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncDetectedGatewayIfAuto()
            }
        }
        pathMonitor.start(queue: pathQueue)
    }

    func syncDetectedGatewayIfAuto() {
        guard !isUsingCustomHost else { return }
        let detected = GatewayDiscoveryService.detectDefaultGateway()
        guard let detected, !detected.isEmpty else {
            compatibility = .offline
            currentGatewayMAC = nil
            isCurrentGatewayVerifiedSupported = false
            consecutiveFailureCount = 0
            quickSetupURL = nil
            didAutoOpenQuickSetupForURL = nil
            overview = .empty
            liveDevicesByMAC.removeAll()
            return
        }

        let detectedMAC = RouterFingerprintService.lookupGatewayMAC(for: detected)
        if currentGatewayMAC == nil, let detectedMAC {
            currentGatewayMAC = detectedMAC
        }

        let hostChanged = (detected != routerHost)
        let macChanged = (detectedMAC != nil && currentGatewayMAC != nil && detectedMAC != currentGatewayMAC)
        let recoveredFromOffline = (compatibility == .offline)

        guard hostChanged || macChanged || recoveredFromOffline else { return }

        routerHost = detected
        currentGatewayMAC = detectedMAC
        hasCompletedInitialPoll = false
        hasVerifiedLoginPasswordState = false
        hasLoadedInitialStaticIPs = false
        previousOnlineMACs.removeAll()
        liveDevicesByMAC.removeAll()
        staticIPReservations.removeAll()
        staticIPByMAC.removeAll()
        portForwardingRules.removeAll()
        liveSpeedHistory.removeAll()
        overview = .empty
        connectionError = nil

        applyCachedCompatibility(forHost: detected, gatewayMAC: detectedMAC)

        let savedPassword = KeychainService.loadPassword(account: detected)
        Task {
            await tendaAdapter.configure(host: detected, password: savedPassword)
            if compatibility == .supportedTenda {
                if isWindowOpen {
                    await refreshNow()
                }
                startPolling()
            }
        }
    }

    func recheckCompatibility() async {
        isCheckingCompatibility = true
        defer { isCheckingCompatibility = false }
        let detected = isUsingCustomHost ? routerHost : GatewayDiscoveryService.detectDefaultGateway()
        guard let detected, !detected.isEmpty else {
            compatibility = .offline
            return
        }

        routerHost = detected
        await tendaAdapter.configure(host: detected, password: KeychainService.loadPassword(account: detected))

        // Try the real Tenda status endpoint first so an already-supported router recovers directly.
        if let snapshot = try? await activeAdapter.fetchStatus() {
            let mac = RouterFingerprintService.lookupGatewayMAC(for: detected)
            currentGatewayMAC = mac
            isCurrentGatewayVerifiedSupported = true
            consecutiveFailureCount = 0
            quickSetupURL = nil
            didAutoOpenQuickSetupForURL = nil
            compatibility = .supportedTenda
            connectionError = nil
            if let mac {
                RouterCompatibilityCache.save(.supportedTenda, forMAC: mac)
            }
            processStatusSnapshot(snapshot)
            startPolling()
            return
        }

        let result = await RouterFingerprintService.detect(gatewayIP: detected)
        currentGatewayMAC = RouterFingerprintService.lookupGatewayMAC(for: detected)
        isCurrentGatewayVerifiedSupported = (result == .supportedTenda)
        compatibility = result
        if result == .supportedTenda {
            connectionError = nil
            await refreshNow()
            startPolling()
        }
    }

    func clearStaleKeychainPasswordIfRemoved() async {
        guard KeychainService.loadPassword(account: routerHost) != nil else { return }
        if let hasPwd = try? await activeAdapter.fetchHasLoginPassword(), !hasPwd {
            KeychainService.deletePassword(account: routerHost)
            await tendaAdapter.configure(host: routerHost, password: nil)
        }
    }

    func resetToDetectedGateway() {
        let detected = GatewayDiscoveryService.detectDefaultGateway() ?? AppConfig.defaultRouterHost
        isUsingCustomHost = false
        UserDefaults.standard.set(false, forKey: "useCustomRouterHost")
        UserDefaults.standard.removeObject(forKey: "routerHost")
        updateConnectionSettings(host: detected, password: KeychainService.loadPassword(account: detected), persistCustomHost: false)
    }

    func attachModelContext(_ context: ModelContext) {
        guard modelContext == nil else { return }
        self.modelContext = context
        startPolling()
    }

    func updateConnectionSettings(host: String, password: String?, persistCustomHost: Bool = true) {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let detected = GatewayDiscoveryService.detectDefaultGateway()
        let finalHost = trimmedHost.isEmpty ? (detected ?? AppConfig.defaultRouterHost) : trimmedHost

        let isCustomOverride = persistCustomHost && !trimmedHost.isEmpty && trimmedHost != detected
        self.isUsingCustomHost = isCustomOverride
        UserDefaults.standard.set(isCustomOverride, forKey: "useCustomRouterHost")

        self.routerHost = finalHost
        if isCustomOverride {
            UserDefaults.standard.set(finalHost, forKey: "routerHost")
        } else {
            UserDefaults.standard.removeObject(forKey: "routerHost")
        }

        if let password {
            KeychainService.savePassword(password, account: finalHost)
        }

        requiresAdminPasswordPrompt = false
        quickSetupURL = nil
        didAutoOpenQuickSetupForURL = nil
        hasCompletedInitialPoll = false
        hasLoadedInitialStaticIPs = false
        previousOnlineMACs.removeAll()
        liveDevicesByMAC.removeAll()
        staticIPReservations.removeAll()
        staticIPByMAC.removeAll()
        portForwardingRules.removeAll()
        liveSpeedHistory.removeAll()

        Task {
            await tendaAdapter.configure(host: finalHost, password: KeychainService.loadPassword(account: finalHost))
            await refreshNow()
        }
    }

    func syncBackgroundAgent() {
        BackgroundMonitorService.sync(
            enabled: notifyOnUnknownDevice,
            intervalSeconds: backgroundPollingInterval
        )
        isBackgroundDisabledInSystemSettings = BackgroundMonitorService.isDisabledInSystemSettings
    }

    /// Reconciles `notifyOnUnknownDevice` with macOS System Settings -> Allow in the Background.
    /// Turning it off in System Settings automatically toggles New Device Alerts off;
    /// turning it back on in System Settings automatically toggles New Device Alerts back on.
    func syncBackgroundApprovalStatus() {
        let wasDisabled = isBackgroundDisabledInSystemSettings
        let disabledNow = BackgroundMonitorService.isDisabledInSystemSettings
        isBackgroundDisabledInSystemSettings = disabledNow

        if disabledNow {
            if notifyOnUnknownDevice {
                notifyOnUnknownDevice = false
            }
        } else if wasDisabled && BackgroundMonitorService.isEnabledInSystemSettings && !notifyOnUnknownDevice {
            notifyOnUnknownDevice = true
        }
    }

    func setWindowOpen(_ open: Bool) {
        guard isWindowOpen != open else { return }
        isWindowOpen = open
        startPolling()
        syncDeviceUsageMonitor()
    }

    private func isDevicesRoute(_ destination: SidebarDestination) -> Bool {
        destination == .devices || destination == .savedDevices
    }

    private func syncDeviceUsageMonitor() {
        if isWindowOpen && activeDestination == .currentUsage {
            deviceUsageMonitor.start(intervalSeconds: 1)
        } else {
            deviceUsageMonitor.stop()
        }
    }

    func setActiveDestination(_ destination: SidebarDestination) {
        guard activeDestination != destination else { return }
        let wasDevices = isDevicesRoute(activeDestination)
        let isDevices = isDevicesRoute(destination)
        activeDestination = destination
        syncDeviceUsageMonitor()
        // Only switch QoS polling rate when entering or leaving Devices routes;
        // Status polling continues uninterrupted across all pages.
        if wasDevices != isDevices {
            startQosPolling()
        }
        if compatibility == .supportedTenda {
            if destination == .staticIP {
                Task {
                    await refreshStaticIPsNow()
                    await refreshQosNow()
                }
            } else if destination == .portForwarding {
                Task {
                    await refreshPortForwardingNow()
                    await refreshQosNow()
                }
            } else if destination == .devices || destination == .savedDevices {
                Task { await refreshStaticIPsNow() }
            }
        }
    }

    func startPolling() {
        startStatusPolling()
        startQosPolling()
    }

    /// Live Refresh for `/goform/getStatus`: runs whenever the window is open and router is supported.
    /// Stops only when minimized, closed (red traffic light), or router is unsupported.
    func startStatusPolling() {
        statusPollingTask?.cancel()
        statusPollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }

                let shouldPollStatus = self.isWindowOpen
                    && self.compatibility == .supportedTenda

                if shouldPollStatus {
                    await self.refreshStatusNow()
                    let sleepNs = UInt64(max(1.0, self.pollingInterval) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: sleepNs)
                } else {
                    return
                }
            }
        }
    }

    /// Dual-rate polling for `/goform/getQos`:
    /// - Live Refresh rate (1-5s) ONLY when window is open AND on the Devices page.
    /// - Background Check rate (30s-5m) everywhere else when New Device Alerts is ON.
    /// - Idle (0 requests) when not on Devices and New Device Alerts is OFF.
    func startQosPolling() {
        qosPollingTask?.cancel()
        qosPollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }

                let shouldLiveQosPoll = self.isWindowOpen
                    && self.isDevicesRoute(self.activeDestination)
                    && self.compatibility == .supportedTenda

                let shouldBackgroundQosPoll = !shouldLiveQosPoll
                    && self.notifyOnUnknownDevice
                    && self.compatibility == .supportedTenda

                if shouldLiveQosPoll {
                    await self.refreshQosNow()
                    let sleepNs = UInt64(max(1.0, self.pollingInterval) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: sleepNs)
                } else if shouldBackgroundQosPoll {
                    let sleepNs = UInt64(max(60, self.backgroundPollingInterval) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: sleepNs)
                    if !Task.isCancelled && self.notifyOnUnknownDevice && self.compatibility == .supportedTenda {
                        await self.refreshQosNow()
                    }
                } else {
                    return
                }
            }
        }
    }

    func refreshNow() async {
        await refreshStatusNow()
        if isDevicesRoute(activeDestination) || activeDestination == .staticIP || activeDestination == .portForwarding {
            await refreshQosNow()
        }
        if activeDestination == .staticIP || isDevicesRoute(activeDestination) || !hasLoadedInitialStaticIPs {
            await refreshStaticIPsNow()
        }
        if activeDestination == .portForwarding {
            await refreshPortForwardingNow()
        }
    }

    func refreshPortForwardingNow() async {
        syncDetectedGatewayIfAuto()
        guard compatibility == .supportedTenda else { return }
        guard !isRefreshingPortForwarding else { return }
        isRefreshingPortForwarding = true
        defer { isRefreshingPortForwarding = false }

        do {
            let snapshot = try await activeAdapter.fetchPortForwardingRules()
            applyPortForwardingSnapshot(snapshot)
        } catch {
            if !(error is CancellationError) {
                if let urlError = error as? URLError, urlError.code == .cancelled { return }
            }
        }
    }

    private func applyPortForwardingSnapshot(_ snapshot: PortForwardingSnapshot) {
        let previousCount = portForwardingRules.count
        dhcpPool = snapshot.dhcpPool
        portForwardingRules = snapshot.rules
        if previousCount != snapshot.rules.count {
            onPortForwardingCountChange?()
        }
    }

    func refreshStaticIPsNow() async {
        syncDetectedGatewayIfAuto()
        guard compatibility == .supportedTenda else { return }
        guard !isRefreshingStaticIPs else { return }
        isRefreshingStaticIPs = true
        defer { isRefreshingStaticIPs = false }

        do {
            let snapshot = try await activeAdapter.fetchStaticIPs()
            applyStaticIPSnapshot(snapshot)
        } catch {
            if !(error is CancellationError) {
                if let urlError = error as? URLError, urlError.code == .cancelled { return }
            }
        }
    }

    private func applyStaticIPSnapshot(_ snapshot: StaticIPSnapshot) {
        let previousCount = staticIPReservations.count
        dhcpPool = snapshot.dhcpPool
        staticIPReservations = snapshot.reservations
        staticIPByMAC = Dictionary(uniqueKeysWithValues: snapshot.reservations.map { ($0.macAddress, $0) })
        hasLoadedInitialStaticIPs = true

        if let context = modelContext,
           let activeGateway = currentGatewayMAC ?? RouterFingerprintService.lookupGatewayMAC(for: routerHost),
           !snapshot.reservations.isEmpty {
            if currentGatewayMAC == nil {
                currentGatewayMAC = activeGateway
            }
            let reservedMACs = Set(snapshot.reservations.map(\.macAddress))
            let existing = (try? context.fetch(FetchDescriptor<KnownDevice>())) ?? []
            var modified = false
            for known in existing where reservedMACs.contains(known.macAddress) {
                if known.addGatewayMAC(activeGateway) {
                    modified = true
                }
            }
            if modified {
                try? context.save()
            }
        }

        if previousCount != snapshot.reservations.count {
            onStaticIPCountChange?()
        }
    }

    func loadRemoteAccessSettings() async {
        syncDetectedGatewayIfAuto()
        guard compatibility == .supportedTenda else { return }
        guard !isLoadingRemoteAccess else { return }
        isLoadingRemoteAccess = true
        remoteAccessError = nil
        onRemoteAccessStateChange?()
        defer {
            isLoadingRemoteAccess = false
            onRemoteAccessStateChange?()
        }

        do {
            remoteAccessSettings = try await activeAdapter.fetchRemoteAccessSettings()
        } catch {
            if !(error is CancellationError) {
                if let urlError = error as? URLError, urlError.code == .cancelled { return }
                remoteAccessError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    func toggleRemoteAccess(isEnabled: Bool) async {
        guard let previous = remoteAccessSettings else { return }

        var updated = previous
        updated.isEnabled = isEnabled
        if isEnabled && updated.accessType == .custom && updated.customIP.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updated.accessType = .anyone
        }

        // Optimistic update: reflect the new toggle state immediately without showing Save loading state.
        isTogglingRemoteAccess = true
        remoteAccessError = nil
        remoteAccessSettings = updated
        onRemoteAccessStateChange?()
        defer {
            isTogglingRemoteAccess = false
            onRemoteAccessStateChange?()
        }

        do {
            try await activeAdapter.updateRemoteAccessSettings(updated)
        } catch {
            // Roll back only if no newer optimistic state replaced this request.
            if remoteAccessSettings == updated {
                remoteAccessSettings = previous
            }
            remoteAccessError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func saveRemoteAccessSettings(_ updated: RemoteAccessSettings) async -> Bool {
        guard !isSavingRemoteAccess else { return false }
        let previous = remoteAccessSettings
        isSavingRemoteAccess = true
        remoteAccessError = nil
        onRemoteAccessStateChange?()
        defer {
            isSavingRemoteAccess = false
            onRemoteAccessStateChange?()
        }

        do {
            try await activeAdapter.updateRemoteAccessSettings(updated)
            remoteAccessSettings = updated
            return true
        } catch {
            remoteAccessSettings = previous
            remoteAccessError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return false
        }
    }

    func refreshStatusNow() async {
        syncDetectedGatewayIfAuto()
        guard !isRefreshingStatus else { return }
        isRefreshingStatus = true
        defer { isRefreshingStatus = false }

        do {
            let snapshot = try await activeAdapter.fetchStatus()
            markConnectedIfNeeded()
            processStatusSnapshot(snapshot)
        } catch {
            await handleRouterError(error)
        }
    }

    func refreshQosNow() async {
        syncDetectedGatewayIfAuto()
        guard !isRefreshingQos else { return }
        isRefreshingQos = true
        defer { isRefreshingQos = false }

        do {
            let snapshot = try await activeAdapter.fetchQos()
            markConnectedIfNeeded()
            processQosSnapshot(snapshot)
        } catch {
            await handleRouterError(error)
        }
    }

    private func markConnectedIfNeeded() {
        consecutiveFailureCount = 0
        quickSetupURL = nil
        didAutoOpenQuickSetupForURL = nil
        if wasDisconnected {
            wasDisconnected = false
            recordEvent(type: .connectionRestored, message: "Reconnected to router at \(routerHost).")
        }
        connectionError = nil
        compatibility = .supportedTenda

        if !isCurrentGatewayVerifiedSupported {
            isCurrentGatewayVerifiedSupported = true
            let mac = currentGatewayMAC ?? RouterFingerprintService.lookupGatewayMAC(for: routerHost)
            if let mac {
                currentGatewayMAC = mac
                RouterCompatibilityCache.save(.supportedTenda, forMAC: mac)
            }
        } else if currentGatewayMAC == nil,
                  let mac = RouterFingerprintService.lookupGatewayMAC(for: routerHost) {
            currentGatewayMAC = mac
            RouterCompatibilityCache.save(.supportedTenda, forMAC: mac)
        }

        if !hasVerifiedLoginPasswordState {
            hasVerifiedLoginPasswordState = true
            Task { await clearStaleKeychainPasswordIfRemoved() }
        }

        if !hasLoadedInitialStaticIPs {
            Task { await refreshStaticIPsNow() }
        }
    }

    private func handleRouterError(_ error: Error) async {
        // Ignore task cancellations (e.g. switching tabs or restarting a polling loop).
        if Task.isCancelled || error is CancellationError {
            return
        }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return
        }

        if let routerError = error as? RouterError {
            if case .quickSetupRequired(let setupURL) = routerError {
                compatibility = .supportedTenda
                requiresAdminPasswordPrompt = false
                quickSetupURL = setupURL
                if didAutoOpenQuickSetupForURL != setupURL {
                    didAutoOpenQuickSetupForURL = setupURL
                    NSWorkspace.shared.open(setupURL)
                }
                return
            }
            if case .authenticationRequired = routerError {
                compatibility = .supportedTenda
                requiresAdminPasswordPrompt = true
                return
            }
            if case .authenticationFailed = routerError {
                compatibility = .supportedTenda
                requiresAdminPasswordPrompt = true
                return
            }
        }

        consecutiveFailureCount += 1

        // If this gateway MAC is already verified as a supported Tenda, never flip to
        // "Unsupported Router" on transient hiccups — only check if the network actually changed.
        if isCurrentGatewayVerifiedSupported {
            if !isUsingCustomHost {
                let detectedIP = GatewayDiscoveryService.detectDefaultGateway()
                guard let detectedIP, !detectedIP.isEmpty else {
                    compatibility = .offline
                    return
                }
                let detectedMAC = RouterFingerprintService.lookupGatewayMAC(for: detectedIP)
                if detectedIP != routerHost || (detectedMAC != nil && currentGatewayMAC != nil && detectedMAC != currentGatewayMAC) {
                    syncDetectedGatewayIfAuto()
                    return
                }
            }

            // Silently tolerate 1-2 dropped packets; show a soft reconnecting banner on 3+.
            if consecutiveFailureCount >= 3 {
                let message = "Cannot reach router at \(routerHost). Retrying…"
                if !wasDisconnected {
                    wasDisconnected = true
                    recordEvent(type: .connectionLost, message: message)
                }
                connectionError = message
            }
            return
        }

        // Unverified gateway: require 2 consecutive failures before fingerprinting so a single
        // startup hiccup never causes a false "Unsupported Router" screen.
        guard consecutiveFailureCount >= 2 else { return }

        let detectedIP = isUsingCustomHost ? routerHost : GatewayDiscoveryService.detectDefaultGateway()
        let fingerprinted = await RouterFingerprintService.detect(gatewayIP: detectedIP)
        compatibility = fingerprinted

        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        if !wasDisconnected {
            wasDisconnected = true
            recordEvent(type: .connectionLost, message: message)
        }
        connectionError = message
    }

    private func processStatusSnapshot(_ snapshot: RouterStatusSnapshot) {
        overview = snapshot.overview
        lastUpdatedAt = snapshot.fetchedAt

        let point = LiveSpeedPoint(
            timestamp: snapshot.fetchedAt,
            downloadKBps: snapshot.overview.totalDownloadKBps,
            uploadKBps: snapshot.overview.totalUploadKBps
        )
        liveSpeedHistory.append(point)
        if liveSpeedHistory.count > AppConfig.maxLiveChartPoints {
            liveSpeedHistory.removeFirst(liveSpeedHistory.count - AppConfig.maxLiveChartPoints)
        }

        if let context = modelContext {
            let sample = SpeedSample(
                timestamp: snapshot.fetchedAt,
                totalDownloadKBps: snapshot.overview.totalDownloadKBps,
                totalUploadKBps: snapshot.overview.totalUploadKBps,
                onlineDeviceCount: snapshot.overview.onlineCount
            )
            context.insert(sample)
            try? context.save()
        }
    }

    private func processQosSnapshot(_ snapshot: RouterQosSnapshot) {
        var newLiveMap: [String: LiveDevice] = [:]
        for dev in snapshot.onlineDevices {
            if let pending = pendingLimitOverrides[dev.macAddress] {
                newLiveMap[dev.macAddress] = dev.withLimits(
                    downloadKBps: pending.downloadKBps,
                    uploadKBps: pending.uploadKBps
                )
            } else {
                newLiveMap[dev.macAddress] = dev
            }
        }
        for dev in snapshot.blockedDevices {
            newLiveMap[dev.macAddress] = dev
        }
        liveDevicesByMAC = newLiveMap

        reconcileQosWithDatabase(snapshot)
    }

    private func reconcileQosWithDatabase(_ snapshot: RouterQosSnapshot) {
        guard let context = modelContext else { return }

        let activeGatewayMAC = currentGatewayMAC ?? RouterFingerprintService.lookupGatewayMAC(for: routerHost)
        if currentGatewayMAC == nil, let activeGatewayMAC {
            currentGatewayMAC = activeGatewayMAC
        }

        let existingDevices = (try? context.fetch(FetchDescriptor<KnownDevice>())) ?? []
        let scopedExistingCount: Int
        if let activeGatewayMAC {
            scopedExistingCount = existingDevices.filter { $0.belongsTo(gatewayMAC: activeGatewayMAC) }.count
        } else {
            scopedExistingCount = existingDevices.count
        }
        let shouldNotifyNewDevices = hasCompletedInitialPoll || scopedExistingCount > 0
        var byMAC: [String: KnownDevice] = Dictionary(uniqueKeysWithValues: existingDevices.map { ($0.macAddress, $0) })

        let allLive = snapshot.onlineDevices + snapshot.blockedDevices
        let currentOnlineMACs = Set(snapshot.onlineDevices.map(\.macAddress))
        let currentBlockedMACs = Set(snapshot.blockedDevices.map(\.macAddress))
        let claimedOnlineIPs = Set(snapshot.onlineDevices.map(\.ipAddress).filter { !$0.isEmpty })

        // Sync authoritative router blacklist state & clear stale duplicate IPs only for devices on this router
        for known in existingDevices {
            if let activeGatewayMAC, !known.belongsTo(gatewayMAC: activeGatewayMAC) {
                continue
            }
            known.isBlocked = currentBlockedMACs.contains(known.macAddress)
            if !currentOnlineMACs.contains(known.macAddress) && claimedOnlineIPs.contains(known.lastIPAddress) {
                known.lastIPAddress = ""
            }
        }

        for live in allLive {
            let mac = live.macAddress
            let vendor = OuiVendorService.shared.lookupVendor(mac: mac)

            if let known = byMAC[mac] {
                known.addGatewayMAC(activeGatewayMAC)
                known.isBlocked = currentBlockedMACs.contains(mac)
                known.lastSeenAt = snapshot.fetchedAt
                if !live.ipAddress.isEmpty {
                    known.lastIPAddress = live.ipAddress
                }
                if !live.routerHostname.isEmpty && live.routerHostname.caseInsensitiveCompare("Unknown") != .orderedSame {
                    known.lastRouterHostname = live.routerHostname
                }
                if known.vendorName == nil, let vendor {
                    known.vendorName = vendor
                }
                if known.deviceModel.isEmpty {
                    let inferred = OuiVendorService.shared.inferModel(
                        hostname: live.routerHostname,
                        vendor: vendor ?? known.vendorName,
                        isThisMac: live.isThisMac
                    )
                    if !inferred.isEmpty {
                        known.deviceModel = inferred
                    }
                }

                // Always auto-restore saved name and speed limits if Tenda forgets them
                if !live.isBlocked {
                    checkAndAutoRestore(known: known, live: live)
                }
            } else {
                let initialRemark = live.routerRemark.trimmingCharacters(in: .whitespacesAndNewlines)
                let initialCustomName: String? = (
                    !initialRemark.isEmpty &&
                    initialRemark.caseInsensitiveCompare("Unknown") != .orderedSame &&
                    initialRemark != live.routerHostname
                ) ? initialRemark : nil

                let inferredModel = OuiVendorService.shared.inferModel(
                    hostname: live.routerHostname,
                    vendor: vendor,
                    isThisMac: live.isThisMac
                )

                let guessedCategory = OuiVendorService.shared.guessCategory(
                    hostname: initialCustomName ?? live.routerHostname,
                    vendor: vendor,
                    isThisMac: live.isThisMac
                )

                let newKnown = KnownDevice(
                    macAddress: mac,
                    customName: initialCustomName,
                    lastRouterHostname: live.routerHostname,
                    lastIPAddress: live.ipAddress,
                    vendorName: vendor,
                    category: guessedCategory,
                    deviceModel: inferredModel,
                    isTrusted: live.isThisMac,
                    savedDownloadLimitKBps: live.downloadLimitKBps,
                    savedUploadLimitKBps: live.uploadLimitKBps,
                    isBlocked: live.isBlocked,
                    firstSeenAt: snapshot.fetchedAt,
                    lastSeenAt: snapshot.fetchedAt,
                    routerGatewayMAC: activeGatewayMAC
                )
                context.insert(newKnown)
                byMAC[mac] = newKnown

                if shouldNotifyNewDevices {
                    recordEvent(
                        type: .deviceJoined,
                        mac: mac,
                        deviceName: newKnown.displayName,
                        message: "New device \(newKnown.displayName) (\(live.ipAddress)) joined the network."
                    )
                    if notifyOnUnknownDevice && !newKnown.isTrusted {
                        NotificationService.shared.notifyNewDevice(
                            name: newKnown.displayName,
                            ip: live.ipAddress,
                            mac: mac
                        )
                    }
                }
            }
        }

        if hasCompletedInitialPoll {
            let joined = currentOnlineMACs.subtracting(previousOnlineMACs)
            for mac in joined {
                if let known = byMAC[mac], known.firstSeenAt < snapshot.fetchedAt.addingTimeInterval(-5) {
                    recordEvent(
                        type: .deviceJoined,
                        mac: mac,
                        deviceName: known.displayName,
                        message: "\(known.displayName) reconnected (\(known.lastIPAddress))."
                    )
                }
            }

            let left = previousOnlineMACs.subtracting(currentOnlineMACs)
            for mac in left {
                if let known = byMAC[mac] {
                    recordEvent(
                        type: .deviceLeft,
                        mac: mac,
                        deviceName: known.displayName,
                        message: "\(known.displayName) went offline."
                    )
                }
            }
        }

        previousOnlineMACs = currentOnlineMACs
        hasCompletedInitialPoll = true
        try? context.save()
    }

    private func checkAndAutoRestore(known: KnownDevice, live: LiveDevice) {
        let mac = known.macAddress
        if pendingLimitOverrides[mac] != nil {
            return
        }
        if let lastAttempt = lastAutoRestoreAttempt[mac], Date.now.timeIntervalSince(lastAttempt) < 30 {
            return
        }

        let needsNameRestore: Bool = {
            guard let saved = known.customName?.trimmingCharacters(in: .whitespacesAndNewlines), !saved.isEmpty else {
                return false
            }
            let currentRemark = live.routerRemark.trimmingCharacters(in: .whitespacesAndNewlines)
            return currentRemark != saved
        }()

        let needsLimitRestore: Bool = (
            (known.savedDownloadLimitKBps > 0 && live.downloadLimitKBps != known.savedDownloadLimitKBps) ||
            (known.savedUploadLimitKBps > 0 && live.uploadLimitKBps != known.savedUploadLimitKBps)
        )

        guard needsNameRestore || needsLimitRestore else { return }

        lastAutoRestoreAttempt[mac] = .now
        let update = DevicePolicyUpdate(
            macAddress: mac,
            customName: known.customName,
            downloadLimitKBps: known.savedDownloadLimitKBps,
            uploadLimitKBps: known.savedUploadLimitKBps,
            isBlocked: known.isBlocked
        )

        let displayName = known.displayName
        Task {
            do {
                try await activeAdapter.applyDevicePolicy(update)
                if needsNameRestore {
                    recordEvent(
                        type: .nameRestored,
                        mac: mac,
                        deviceName: displayName,
                        message: "Router forgot alias for \(mac); automatically restored “\(displayName)”."
                    )
                }
                if needsLimitRestore {
                    recordEvent(
                        type: .limitRestored,
                        mac: mac,
                        deviceName: displayName,
                        message: "Re-applied saved speed limit (↓ \(NetworkFormatting.formatLimit(kbps: update.downloadLimitKBps, unit: self.speedUnit)) / ↑ \(NetworkFormatting.formatLimit(kbps: update.uploadLimitKBps, unit: self.speedUnit))) to \(displayName)."
                    )
                }
            } catch {
                // Silent retry on next cooldown window; local name remains intact
            }
        }
    }

    // MARK: - User Actions (Persist Locally + Push to Router)

    func saveDeviceChanges(
        device: KnownDevice,
        name: String,
        category: DeviceCategory,
        deviceModel: String,
        isTrusted: Bool,
        downloadLimitKBps: Int,
        uploadLimitKBps: Int,
        isBlocked: Bool
    ) async throws {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = deviceModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousName = device.displayName
        let nameChanged = (device.customName ?? "") != trimmedName
        let limitChanged = device.savedDownloadLimitKBps != downloadLimitKBps || device.savedUploadLimitKBps != uploadLimitKBps
        let blockChanged = device.isBlocked != isBlocked

        device.customName = trimmedName.isEmpty ? nil : trimmedName
        device.category = category
        device.deviceModel = trimmedModel
        device.isTrusted = isTrusted
        device.savedDownloadLimitKBps = max(0, downloadLimitKBps)
        device.savedUploadLimitKBps = max(0, uploadLimitKBps)
        device.isBlocked = isBlocked
        try? modelContext?.save()

        let update = DevicePolicyUpdate(
            macAddress: device.macAddress,
            customName: device.customName,
            downloadLimitKBps: device.savedDownloadLimitKBps,
            uploadLimitKBps: device.savedUploadLimitKBps,
            isBlocked: device.isBlocked
        )
        try await activeAdapter.applyDevicePolicy(update)

        if nameChanged {
            recordEvent(
                type: .deviceRenamed,
                mac: device.macAddress,
                deviceName: device.displayName,
                message: "Renamed “\(previousName)” → “\(device.displayName)”."
            )
            // Keep the Tenda Static IP remark in sync with the device's name.
            if let existingReservation = staticIPByMAC[device.macAddress] {
                try? await setStaticIP(
                    macAddress: device.macAddress,
                    ipAddress: existingReservation.ipAddress,
                    remark: device.displayName
                )
            }
        }
        if limitChanged {
            recordEvent(
                type: .limitChanged,
                mac: device.macAddress,
                deviceName: device.displayName,
                message: "Set \(device.displayName) limit to ↓ \(NetworkFormatting.formatLimit(kbps: downloadLimitKBps, unit: speedUnit)) / ↑ \(NetworkFormatting.formatLimit(kbps: uploadLimitKBps, unit: speedUnit))."
            )
        }
        if blockChanged {
            recordEvent(
                type: isBlocked ? .deviceBlocked : .deviceUnblocked,
                mac: device.macAddress,
                deviceName: device.displayName,
                message: isBlocked ? "Blocked internet access for \(device.displayName)." : "Restored internet access for \(device.displayName)."
            )
        }

        await refreshQosNow()
    }

    func deleteDevice(_ device: KnownDevice) {
        guard let context = modelContext else { return }
        let mac = device.macAddress
        lastAutoRestoreAttempt.removeValue(forKey: mac)
        if let activeGateway = currentGatewayMAC {
            device.removeGatewayMAC(activeGateway)
            if device.routerGatewayMACs.isEmpty {
                context.delete(device)
            }
        } else {
            context.delete(device)
        }
        try? context.save()
    }

    func quickSetLimit(device: KnownDevice, downloadKBps: Int, uploadKBps: Int) async {
        let mac = device.macAddress
        let normalizedDown = max(0, downloadKBps)
        let normalizedUp = max(0, uploadKBps)
        let previousSavedDown = device.savedDownloadLimitKBps
        let previousSavedUp = device.savedUploadLimitKBps
        let previousLive = liveDevicesByMAC[mac]
        let token = UUID()

        // Optimistically update both SwiftData and live device state immediately (0ms UI lag).
        pendingLimitOverrides[mac] = OptimisticLimitOverride(
            downloadKBps: normalizedDown,
            uploadKBps: normalizedUp,
            token: token
        )
        device.savedDownloadLimitKBps = normalizedDown
        device.savedUploadLimitKBps = normalizedUp
        if let existingLive = previousLive {
            liveDevicesByMAC[mac] = existingLive.withLimits(
                downloadKBps: normalizedDown,
                uploadKBps: normalizedUp
            )
        }
        try? modelContext?.save()

        let update = DevicePolicyUpdate(
            macAddress: mac,
            customName: device.customName,
            downloadLimitKBps: normalizedDown,
            uploadLimitKBps: normalizedUp,
            isBlocked: device.isBlocked
        )

        do {
            try await activeAdapter.applyDevicePolicy(update)
            if pendingLimitOverrides[mac]?.token == token {
                pendingLimitOverrides.removeValue(forKey: mac)
            }
            recordEvent(
                type: .limitChanged,
                mac: mac,
                deviceName: device.displayName,
                message: "Set \(device.displayName) limit to ↓ \(NetworkFormatting.formatLimit(kbps: normalizedDown, unit: speedUnit)) / ↑ \(NetworkFormatting.formatLimit(kbps: normalizedUp, unit: speedUnit))."
            )
            flashBanner("Updated \(device.displayName) limit to \(NetworkFormatting.formatLimit(kbps: normalizedDown, unit: speedUnit))")
            await refreshQosNow()
        } catch {
            // Roll back to previous values if this is still the latest in-flight change for this device.
            if pendingLimitOverrides[mac]?.token == token {
                pendingLimitOverrides.removeValue(forKey: mac)
                device.savedDownloadLimitKBps = previousSavedDown
                device.savedUploadLimitKBps = previousSavedUp
                if let currentLive = liveDevicesByMAC[mac] {
                    liveDevicesByMAC[mac] = currentLive.withLimits(
                        downloadKBps: previousLive?.downloadLimitKBps ?? previousSavedDown,
                        uploadKBps: previousLive?.uploadLimitKBps ?? previousSavedUp
                    )
                }
                try? modelContext?.save()
            }
            connectionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func quickToggleBlock(device: KnownDevice) async {
        let nextBlocked = !device.isBlocked
        if nextBlocked && liveDevicesByMAC[device.macAddress]?.isThisMac == true {
            return
        }
        do {
            try await saveDeviceChanges(
                device: device,
                name: device.customName ?? "",
                category: device.category,
                deviceModel: device.deviceModel,
                isTrusted: device.isTrusted,
                downloadLimitKBps: device.savedDownloadLimitKBps,
                uploadLimitKBps: device.savedUploadLimitKBps,
                isBlocked: nextBlocked
            )
            flashBanner(nextBlocked ? "Blocked \(device.displayName)" : "Unblocked \(device.displayName)")
        } catch {
            connectionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func rebootRouter() async throws {
        try await activeAdapter.rebootRouter()
        recordEvent(type: .routerRebooted, message: "Triggered router reboot at \(routerHost).")
        flashBanner("Router reboot command sent. Reconnecting automatically…")
    }

    // MARK: - Static IP Reservations (Two-Way Sync with Tenda Web)

    static let maxStaticIPReservations = 20

    func staticIPReservation(forMAC mac: String) -> StaticIPReservation? {
        staticIPByMAC[NetworkFormatting.normalizeMAC(mac)]
    }

    func reservationUsingIP(_ ip: String, excludingMAC mac: String) -> StaticIPReservation? {
        let normalizedMAC = NetworkFormatting.normalizeMAC(mac)
        return staticIPReservations.first { $0.ipAddress == ip && $0.macAddress != normalizedMAC }
    }

    func onlineDeviceUsingIP(_ ip: String, excludingMAC mac: String) -> LiveDevice? {
        let normalizedMAC = NetworkFormatting.normalizeMAC(mac)
        return liveDevicesByMAC.values.first { !$0.isBlocked && $0.ipAddress == ip && $0.macAddress != normalizedMAC }
    }

    func suggestedHostOctet(forMAC mac: String, liveIP: String?) -> Int {
        let normalizedMAC = NetworkFormatting.normalizeMAC(mac)
        if let existing = staticIPByMAC[normalizedMAC]?.lastOctet {
            return existing
        }
        if let liveIP,
           liveIP.hasPrefix(dhcpPool.prefix),
           let octetStr = liveIP.split(separator: ".").last,
           let octet = Int(octetStr),
           octet >= dhcpPool.startHost && octet <= dhcpPool.endHost,
           reservationUsingIP(liveIP, excludingMAC: normalizedMAC) == nil {
            return octet
        }
        let reservedIPs = Set(staticIPReservations.filter { $0.macAddress != normalizedMAC }.map(\.ipAddress))
        let onlineIPs = Set(liveDevicesByMAC.values.filter { !$0.isBlocked && $0.macAddress != normalizedMAC }.map(\.ipAddress))
        for candidate in dhcpPool.startHost...dhcpPool.endHost {
            let full = dhcpPool.fullIP(forHost: candidate)
            if !reservedIPs.contains(full) && !onlineIPs.contains(full) {
                return candidate
            }
        }
        for candidate in dhcpPool.startHost...dhcpPool.endHost {
            let full = dhcpPool.fullIP(forHost: candidate)
            if !reservedIPs.contains(full) {
                return candidate
            }
        }
        return dhcpPool.startHost
    }

    func setStaticIP(macAddress: String, ipAddress: String, remark: String) async throws {
        let normalizedMAC = NetworkFormatting.normalizeMAC(macAddress)
        let trimmedIP = ipAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRemark = remark.trimmingCharacters(in: .whitespacesAndNewlines)

        // Always fetch the latest list from Tenda first so changes made in Tenda Web are preserved.
        let latest = try await activeAdapter.fetchStaticIPs()
        applyStaticIPSnapshot(latest)

        let pool = latest.dhcpPool
        guard trimmedIP.hasPrefix(pool.prefix),
              let hostStr = trimmedIP.split(separator: ".").last,
              let hostOctet = Int(hostStr),
              hostOctet >= pool.startHost && hostOctet <= pool.endHost else {
            throw RouterError.saveFailed(
                action: "save static IP",
                reason: "IP must be between \(pool.fullIP(forHost: pool.startHost)) and \(pool.fullIP(forHost: pool.endHost))"
            )
        }
        guard trimmedIP != pool.lanIP else {
            throw RouterError.saveFailed(action: "save static IP", reason: "IP cannot be the router's own address (\(pool.lanIP))")
        }

        if let conflicting = latest.reservations.first(where: { $0.ipAddress == trimmedIP && $0.macAddress != normalizedMAC }) {
            let owner = conflicting.remark.isEmpty ? conflicting.macAddress : conflicting.remark
            throw RouterError.saveFailed(action: "save static IP", reason: "\(trimmedIP) is already reserved for \(owner)")
        }

        var nextList = latest.reservations
        let newEntry = StaticIPReservation(ipAddress: trimmedIP, macAddress: normalizedMAC, remark: trimmedRemark)
        if let idx = nextList.firstIndex(where: { $0.macAddress == normalizedMAC }) {
            nextList[idx] = newEntry
        } else {
            guard nextList.count < Self.maxStaticIPReservations else {
                throw RouterError.saveFailed(action: "save static IP", reason: "Tenda supports at most \(Self.maxStaticIPReservations) static IP entries")
            }
            nextList.append(newEntry)
        }

        try await activeAdapter.updateStaticIPs(nextList)
        let refreshed = try await activeAdapter.fetchStaticIPs()
        applyStaticIPSnapshot(refreshed)
    }

    func removeStaticIP(macAddress: String) async throws {
        let normalizedMAC = NetworkFormatting.normalizeMAC(macAddress)
        let latest = try await activeAdapter.fetchStaticIPs()
        let nextList = latest.reservations.filter { $0.macAddress != normalizedMAC }
        try await activeAdapter.updateStaticIPs(nextList)
        let refreshed = try await activeAdapter.fetchStaticIPs()
        applyStaticIPSnapshot(refreshed)
    }

    // MARK: - Port Forwarding Rules (Two-Way Sync with Tenda Web)

    static let maxPortForwardingRules = 16

    func addPortForwardingRule(
        internalIP: String,
        internalPort: Int,
        externalPort: Int,
        protocolType: PortForwardingProtocol
    ) async throws {
        let trimmedIP = internalIP.trimmingCharacters(in: .whitespacesAndNewlines)

        let latest = try await activeAdapter.fetchPortForwardingRules()
        applyPortForwardingSnapshot(latest)

        let pool = latest.dhcpPool
        guard trimmedIP.hasPrefix(pool.prefix),
              let hostStr = trimmedIP.split(separator: ".").last,
              let hostOctet = Int(hostStr),
              hostOctet >= 1 && hostOctet <= 254,
              trimmedIP != pool.lanIP else {
            throw RouterError.saveFailed(
                action: "add port forwarding rule",
                reason: "Internal IP must be a valid device address on \(pool.prefix)x (not \(pool.lanIP))"
            )
        }
        guard (1...65535).contains(internalPort) else {
            throw RouterError.saveFailed(action: "add port forwarding rule", reason: "Internal port must be between 1 and 65535")
        }
        guard (1...65535).contains(externalPort) else {
            throw RouterError.saveFailed(action: "add port forwarding rule", reason: "External port must be between 1 and 65535")
        }
        if latest.rules.contains(where: { $0.externalPort == externalPort }) {
            throw RouterError.saveFailed(action: "add port forwarding rule", reason: "External port \(externalPort) is already forwarded")
        }
        guard latest.rules.count < Self.maxPortForwardingRules else {
            throw RouterError.saveFailed(action: "add port forwarding rule", reason: "Tenda supports at most \(Self.maxPortForwardingRules) port forwarding rules")
        }

        var nextList = latest.rules
        nextList.append(PortForwardingRule(
            internalIP: trimmedIP,
            internalPort: internalPort,
            externalPort: externalPort,
            protocolType: protocolType
        ))
        try await activeAdapter.updatePortForwardingRules(nextList)
        let refreshed = try await activeAdapter.fetchPortForwardingRules()
        applyPortForwardingSnapshot(refreshed)
    }

    func removePortForwardingRule(_ rule: PortForwardingRule) async throws {
        let latest = try await activeAdapter.fetchPortForwardingRules()
        let nextList = latest.rules.filter { $0 != rule }
        try await activeAdapter.updatePortForwardingRules(nextList)
        let refreshed = try await activeAdapter.fetchPortForwardingRules()
        applyPortForwardingSnapshot(refreshed)
    }

    func mergedDevices(from knownDevices: [KnownDevice]) -> [MergedDevice] {
        let filtered: [KnownDevice]
        if let activeGateway = currentGatewayMAC, !activeGateway.isEmpty {
            filtered = knownDevices.filter { known in
                known.belongsTo(gatewayMAC: activeGateway) || liveDevicesByMAC[known.macAddress] != nil
            }
        } else {
            filtered = knownDevices
        }

        return filtered.map { known in
            MergedDevice(
                macAddress: known.macAddress,
                known: known,
                live: liveDevicesByMAC[known.macAddress]
            )
        }
    }

    func recordEvent(type: NetworkEventType, mac: String? = nil, deviceName: String? = nil, message: String) {
        guard let context = modelContext else { return }
        let event = NetworkEvent(type: type, deviceMAC: mac, deviceName: deviceName, message: message)
        context.insert(event)
        try? context.save()
    }

    private func flashBanner(_ text: String) {
        statusBanner = text
        Task {
            try? await Task.sleep(for: .seconds(4))
            if statusBanner == text {
                statusBanner = nil
            }
        }
    }
}
