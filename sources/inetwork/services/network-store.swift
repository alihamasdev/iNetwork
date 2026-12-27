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

enum DeviceSortMode: String, CaseIterable, Identifiable, Sendable {
    case ipAddress = "IP Address"
    case downloadSpeed = "Download Speed"
    case uploadSpeed = "Upload Speed"

    var id: String { rawValue }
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
        }
    }

    var backgroundPollingInterval: Int = {
        let saved = UserDefaults.standard.integer(forKey: "backgroundPollingInterval")
        return saved >= 30 ? saved : 30
    }() {
        didSet {
            UserDefaults.standard.set(backgroundPollingInterval, forKey: "backgroundPollingInterval")
            syncBackgroundAgent()
            startPolling()
        }
    }

    var notifyOnUnknownDevice: Bool = UserDefaults.standard.object(forKey: "notifyOnUnknownDevice") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(notifyOnUnknownDevice, forKey: "notifyOnUnknownDevice")
            syncBackgroundAgent()
            startPolling()
        }
    }
    var deviceSortMode: DeviceSortMode = {
        if let raw = UserDefaults.standard.string(forKey: "deviceSortMode"),
           let parsed = DeviceSortMode(rawValue: raw) {
            return parsed
        }
        return .ipAddress
    }() {
        didSet {
            UserDefaults.standard.set(deviceSortMode.rawValue, forKey: "deviceSortMode")
        }
    }

    var appearance: AppAppearance = {
        if let raw = UserDefaults.standard.string(forKey: "appAppearance"),
           let parsed = AppAppearance(rawValue: raw) {
            return parsed
        }
        return .system
    }() {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: "appAppearance")
            onAppearanceChange?(appearance)
        }
    }

    var onAppearanceChange: ((AppAppearance) -> Void)?

    private(set) var isWindowActive: Bool = true
    private(set) var activeDestination: SidebarDestination = .status
    var requiresAdminPasswordPrompt: Bool = false

    private(set) var overview: RouterOverview = .empty
    private(set) var liveDevicesByMAC: [String: LiveDevice] = [:]
    private(set) var liveSpeedHistory: [LiveSpeedPoint] = []
    private(set) var lastUpdatedAt: Date?
    private(set) var isRefreshing: Bool = false
    private(set) var connectionError: String?
    private(set) var statusBanner: String?
    private(set) var compatibility: RouterCompatibility = .supportedTenda
    private(set) var isCheckingCompatibility: Bool = false

    private var modelContext: ModelContext?
    private var tendaAdapter: TendaRouterAdapter
    private var pollingTask: Task<Void, Never>?
    private let pathMonitor = NWPathMonitor()
    private let pathQueue = DispatchQueue(label: "com.inetwork.path-monitor")
    private var previousOnlineMACs: Set<String> = []
    private var hasCompletedInitialPoll = false
    private var hasVerifiedLoginPasswordState = false
    private var wasDisconnected = false
    private var lastAutoRestoreAttempt: [String: Date] = [:]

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
        startNetworkPathMonitor()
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
            overview = .empty
            liveDevicesByMAC.removeAll()
            return
        }
        guard detected != routerHost || compatibility != .supportedTenda else { return }

        routerHost = detected
        hasCompletedInitialPoll = false
        hasVerifiedLoginPasswordState = false
        compatibility = .supportedTenda
        previousOnlineMACs.removeAll()
        liveDevicesByMAC.removeAll()
        liveSpeedHistory.removeAll()
        overview = .empty
        connectionError = nil

        let savedPassword = KeychainService.loadPassword(account: detected)
        Task {
            await tendaAdapter.configure(host: detected, password: savedPassword)
            if isWindowActive && activeDestination.needsLivePolling {
                await refreshNow()
            }
        }
    }

    func recheckCompatibility() async {
        isCheckingCompatibility = true
        defer { isCheckingCompatibility = false }
        let detected = isUsingCustomHost ? routerHost : GatewayDiscoveryService.detectDefaultGateway()
        if let detected, !detected.isEmpty {
            routerHost = detected
            await tendaAdapter.configure(host: detected, password: KeychainService.loadPassword(account: detected))
        }
        let result = await RouterFingerprintService.detect(gatewayIP: detected)
        compatibility = result
        if result == .supportedTenda {
            connectionError = nil
            await refreshNow()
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
        hasCompletedInitialPoll = false
        previousOnlineMACs.removeAll()
        liveDevicesByMAC.removeAll()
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
    }

    func setWindowActive(_ active: Bool) {
        isWindowActive = active
        if active && activeDestination.needsLivePolling {
            Task { await refreshNow() }
        }
        startPolling()
    }

    func setActiveDestination(_ destination: SidebarDestination) {
        activeDestination = destination
        if isWindowActive && destination.needsLivePolling {
            Task { await refreshNow() }
        }
        startPolling()
    }

    func startPolling() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }

                let shouldLivePoll = self.isWindowActive
                    && self.activeDestination.needsLivePolling
                    && self.compatibility == .supportedTenda

                let shouldBackgroundPoll = !shouldLivePoll
                    && self.notifyOnUnknownDevice
                    && self.compatibility == .supportedTenda

                if shouldLivePoll {
                    await self.refreshNow()
                    let sleepNs = UInt64(max(1.0, self.pollingInterval) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: sleepNs)
                } else if shouldBackgroundPoll {
                    let sleepNs = UInt64(max(30, self.backgroundPollingInterval) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: sleepNs)
                    if !Task.isCancelled && self.notifyOnUnknownDevice && self.compatibility == .supportedTenda {
                        await self.refreshNow()
                    }
                } else {
                    // Idle until state changes (setWindowActive / setActiveDestination restarts this task)
                    return
                }
            }
        }
    }

    func refreshNow() async {
        syncDetectedGatewayIfAuto()
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let snapshot = try await activeAdapter.fetchSnapshot()
            if wasDisconnected {
                wasDisconnected = false
                recordEvent(type: .connectionRestored, message: "Reconnected to router at \(routerHost).")
            }
            connectionError = nil
            compatibility = .supportedTenda
            processSnapshot(snapshot)
            if !hasVerifiedLoginPasswordState {
                hasVerifiedLoginPasswordState = true
                Task { await clearStaleKeychainPasswordIfRemoved() }
            }
        } catch let routerError as RouterError {
            if case .authenticationRequired = routerError {
                compatibility = .supportedTenda
                requiresAdminPasswordPrompt = true
            } else if case .authenticationFailed = routerError {
                compatibility = .supportedTenda
                requiresAdminPasswordPrompt = true
            } else {
                // Non-auth failure (unreachable or invalid response) -> fingerprint gateway to explain why
                let detectedIP = isUsingCustomHost ? routerHost : GatewayDiscoveryService.detectDefaultGateway()
                let fingerprinted = await RouterFingerprintService.detect(gatewayIP: detectedIP)
                compatibility = fingerprinted
            }
            let message = routerError.errorDescription ?? routerError.localizedDescription
            if !wasDisconnected {
                wasDisconnected = true
                recordEvent(type: .connectionLost, message: message)
            }
            connectionError = message
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            if !wasDisconnected {
                wasDisconnected = true
                recordEvent(type: .connectionLost, message: message)
            }
            connectionError = message
        }
    }

    private func processSnapshot(_ snapshot: RouterSnapshot) {
        overview = snapshot.overview
        lastUpdatedAt = snapshot.fetchedAt

        var newLiveMap: [String: LiveDevice] = [:]
        for dev in snapshot.onlineDevices {
            newLiveMap[dev.macAddress] = dev
        }
        for dev in snapshot.blockedDevices {
            newLiveMap[dev.macAddress] = dev
        }
        liveDevicesByMAC = newLiveMap

        let point = LiveSpeedPoint(
            timestamp: snapshot.fetchedAt,
            downloadKBps: snapshot.overview.totalDownloadKBps,
            uploadKBps: snapshot.overview.totalUploadKBps
        )
        liveSpeedHistory.append(point)
        if liveSpeedHistory.count > AppConfig.maxLiveChartPoints {
            liveSpeedHistory.removeFirst(liveSpeedHistory.count - AppConfig.maxLiveChartPoints)
        }

        reconcileWithDatabase(snapshot)
    }

    private func reconcileWithDatabase(_ snapshot: RouterSnapshot) {
        guard let context = modelContext else { return }

        let sample = SpeedSample(
            timestamp: snapshot.fetchedAt,
            totalDownloadKBps: snapshot.overview.totalDownloadKBps,
            totalUploadKBps: snapshot.overview.totalUploadKBps,
            onlineDeviceCount: snapshot.overview.onlineCount
        )
        context.insert(sample)

        let existingDevices = (try? context.fetch(FetchDescriptor<KnownDevice>())) ?? []
        var byMAC: [String: KnownDevice] = Dictionary(uniqueKeysWithValues: existingDevices.map { ($0.macAddress, $0) })

        let allLive = snapshot.onlineDevices + snapshot.blockedDevices
        let currentOnlineMACs = Set(snapshot.onlineDevices.map(\.macAddress))
        let currentBlockedMACs = Set(snapshot.blockedDevices.map(\.macAddress))
        let claimedOnlineIPs = Set(snapshot.onlineDevices.map(\.ipAddress).filter { !$0.isEmpty })

        // Sync authoritative router blacklist state & clear stale duplicate IPs on offline devices
        for known in existingDevices {
            known.isBlocked = currentBlockedMACs.contains(known.macAddress)
            if !currentOnlineMACs.contains(known.macAddress) && claimedOnlineIPs.contains(known.lastIPAddress) {
                known.lastIPAddress = ""
            }
        }

        for live in allLive {
            let mac = live.macAddress
            let vendor = OuiVendorService.shared.lookupVendor(mac: mac)

            if let known = byMAC[mac] {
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
                    lastSeenAt: snapshot.fetchedAt
                )
                context.insert(newKnown)
                byMAC[mac] = newKnown

                if hasCompletedInitialPoll {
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
                        message: "Re-applied saved speed limit (↓ \(NetworkFormatting.formatLimit(kbps: update.downloadLimitKBps)) / ↑ \(NetworkFormatting.formatLimit(kbps: update.uploadLimitKBps))) to \(displayName)."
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
        }
        if limitChanged {
            recordEvent(
                type: .limitChanged,
                mac: device.macAddress,
                deviceName: device.displayName,
                message: "Set \(device.displayName) limit to ↓ \(NetworkFormatting.formatLimit(kbps: downloadLimitKBps)) / ↑ \(NetworkFormatting.formatLimit(kbps: uploadLimitKBps))."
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

        await refreshNow()
    }

    func deleteDevice(_ device: KnownDevice) {
        guard let context = modelContext else { return }
        let mac = device.macAddress
        lastAutoRestoreAttempt.removeValue(forKey: mac)
        context.delete(device)
        try? context.save()
    }

    func quickSetLimit(device: KnownDevice, downloadKBps: Int, uploadKBps: Int) async {
        do {
            try await saveDeviceChanges(
                device: device,
                name: device.customName ?? "",
                category: device.category,
                deviceModel: device.deviceModel,
                isTrusted: device.isTrusted,
                downloadLimitKBps: downloadKBps,
                uploadLimitKBps: uploadKBps,
                isBlocked: false
            )
            flashBanner("Updated \(device.displayName) limit to \(NetworkFormatting.formatLimit(kbps: downloadKBps))")
        } catch {
            connectionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func quickToggleBlock(device: KnownDevice) async {
        do {
            let nextBlocked = !device.isBlocked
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

    func mergedDevices(from knownDevices: [KnownDevice]) -> [MergedDevice] {
        knownDevices.map { known in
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
