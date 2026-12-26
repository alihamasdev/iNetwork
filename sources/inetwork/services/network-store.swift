import Foundation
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
    var ipAddress: String { live?.ipAddress.isEmpty == false ? (live?.ipAddress ?? known.lastIPAddress) : known.lastIPAddress }
    var downloadSpeedKBps: Double { live?.downloadSpeedKBps ?? 0 }
    var uploadSpeedKBps: Double { live?.uploadSpeedKBps ?? 0 }
    var activeDownloadLimitKBps: Int { live?.downloadLimitKBps ?? known.savedDownloadLimitKBps }
    var activeUploadLimitKBps: Int { live?.uploadLimitKBps ?? known.savedUploadLimitKBps }
    var isThisMac: Bool { live?.isThisMac ?? false }
}

@Observable
@MainActor
final class NetworkStore {
    var adapterKind: RouterAdapterKind = .tendaF3
    var routerHost: String = UserDefaults.standard.string(forKey: "routerHost") ?? AppConfig.defaultRouterHost
    var pollingInterval: TimeInterval = AppConfig.defaultPollingInterval
    var isPollingEnabled: Bool = true
    var notifyOnUnknownDevice: Bool = UserDefaults.standard.object(forKey: "notifyOnUnknownDevice") as? Bool ?? true
    var showSpeedsInMenuBar: Bool = UserDefaults.standard.object(forKey: "showSpeedsInMenuBar") as? Bool ?? true

    private(set) var overview: RouterOverview = .empty
    private(set) var liveDevicesByMAC: [String: LiveDevice] = [:]
    private(set) var liveSpeedHistory: [LiveSpeedPoint] = []
    private(set) var lastUpdatedAt: Date?
    private(set) var isRefreshing: Bool = false
    private(set) var connectionError: String?
    private(set) var statusBanner: String?

    private var modelContext: ModelContext?
    private var tendaAdapter: TendaRouterAdapter
    private var mockAdapter: MockRouterAdapter
    private var pollingTask: Task<Void, Never>?
    private var previousOnlineMACs: Set<String> = []
    private var hasCompletedInitialPoll = false
    private var wasDisconnected = false
    private var lastAutoRestoreAttempt: [String: Date] = [:]

    var activeAdapter: any RouterAdapter {
        switch adapterKind {
        case .tendaF3: tendaAdapter
        case .mock: mockAdapter
        }
    }

    init() {
        let savedHost = UserDefaults.standard.string(forKey: "routerHost") ?? AppConfig.defaultRouterHost
        let savedPassword = KeychainService.loadPassword(account: savedHost)
        self.tendaAdapter = TendaRouterAdapter(host: savedHost, password: savedPassword)
        self.mockAdapter = MockRouterAdapter()
    }

    func attachModelContext(_ context: ModelContext) {
        guard modelContext == nil else { return }
        self.modelContext = context
        startPolling()
    }

    func updateConnectionSettings(host: String, password: String?, kind: RouterAdapterKind) {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalHost = trimmedHost.isEmpty ? AppConfig.defaultRouterHost : trimmedHost

        self.routerHost = finalHost
        self.adapterKind = kind
        UserDefaults.standard.set(finalHost, forKey: "routerHost")

        if let password {
            KeychainService.savePassword(password, account: finalHost)
        }

        hasCompletedInitialPoll = false
        previousOnlineMACs.removeAll()
        liveDevicesByMAC.removeAll()
        liveSpeedHistory.removeAll()

        Task {
            await tendaAdapter.configure(host: finalHost, password: KeychainService.loadPassword(account: finalHost))
            await refreshNow()
        }
    }

    func startPolling() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                if self.isPollingEnabled {
                    await self.refreshNow()
                }
                let sleepNs = UInt64(max(1.0, self.pollingInterval) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: sleepNs)
            }
        }
    }

    func refreshNow() async {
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
            processSnapshot(snapshot)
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

        // Persist speed sample every poll (capped to keep SQLite lean)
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

                // Auto-restore check: if Tenda forgot our saved custom name or dropped our speed limit!
                if known.autoReapplyToRouter && !live.isBlocked {
                    checkAndAutoRestore(known: known, live: live)
                }
            } else {
                // Brand-new device discovered!
                let initialRemark = live.routerRemark.trimmingCharacters(in: .whitespacesAndNewlines)
                let initialCustomName: String? = (
                    !initialRemark.isEmpty &&
                    initialRemark.caseInsensitiveCompare("Unknown") != .orderedSame &&
                    initialRemark != live.routerHostname
                ) ? initialRemark : nil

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
                    isTrusted: live.isThisMac,
                    savedDownloadLimitKBps: live.downloadLimitKBps,
                    savedUploadLimitKBps: live.uploadLimitKBps,
                    isBlocked: live.isBlocked,
                    autoReapplyToRouter: true,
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
        // Cooldown of 30s per MAC so we never spam the router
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
        customName: String,
        category: DeviceCategory,
        notes: String,
        isTrusted: Bool,
        downloadLimitKBps: Int,
        uploadLimitKBps: Int,
        isBlocked: Bool,
        autoReapply: Bool
    ) async throws {
        let trimmedName = customName.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousName = device.displayName
        let nameChanged = (device.customName ?? "") != trimmedName
        let limitChanged = device.savedDownloadLimitKBps != downloadLimitKBps || device.savedUploadLimitKBps != uploadLimitKBps
        let blockChanged = device.isBlocked != isBlocked

        // 1. Always save locally first so the user NEVER loses their custom name or notes
        device.customName = trimmedName.isEmpty ? nil : trimmedName
        device.category = category
        device.notes = notes
        device.isTrusted = isTrusted
        device.savedDownloadLimitKBps = max(0, downloadLimitKBps)
        device.savedUploadLimitKBps = max(0, uploadLimitKBps)
        device.isBlocked = isBlocked
        device.autoReapplyToRouter = autoReapply
        try? modelContext?.save()

        // 2. Push to router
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
                message: "Renamed “\(previousName)” → “\(device.displayName)” (saved permanently)."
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

    func quickSetLimit(device: KnownDevice, downloadKBps: Int, uploadKBps: Int) async {
        do {
            try await saveDeviceChanges(
                device: device,
                customName: device.customName ?? "",
                category: device.category,
                notes: device.notes,
                isTrusted: device.isTrusted,
                downloadLimitKBps: downloadKBps,
                uploadLimitKBps: uploadKBps,
                isBlocked: false,
                autoReapply: device.autoReapplyToRouter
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
                customName: device.customName ?? "",
                category: device.category,
                notes: device.notes,
                isTrusted: device.isTrusted,
                downloadLimitKBps: device.savedDownloadLimitKBps,
                uploadLimitKBps: device.savedUploadLimitKBps,
                isBlocked: nextBlocked,
                autoReapply: device.autoReapplyToRouter
            )
            flashBanner(nextBlocked ? "Blocked \(device.displayName)" : "Unblocked \(device.displayName)")
        } catch {
            connectionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func simulateRouterWipeInDemo() async {
        guard adapterKind == .mock else { return }
        await mockAdapter.simulateRouterMemoryWipe()
        lastAutoRestoreAttempt.removeAll()
        flashBanner("Simulated Tenda memory wipe — watch iNetwork auto-restore saved names & limits!")
        await refreshNow()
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
