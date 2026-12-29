import SwiftData
import SwiftUI

struct DeviceDetailSheet: View {
    @Environment(NetworkStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Query private var knownDevices: [KnownDevice]

    let device: KnownDevice

    @State private var name: String
    @State private var category: DeviceCategory
    @State private var deviceModel: String
    @State private var isTrusted: Bool
    @State private var downloadLimitKBps: Int
    @State private var uploadLimitKBps: Int
    @State private var reserveStaticIP: Bool = false
    @State private var staticOctetText: String = ""
    @State private var hasInitializedStaticIP = false
    @State private var isSaving = false
    @State private var saveError: String?

    private func limitOptions(for presets: [Int], current: Int) -> [(title: String, value: Int)] {
        var values = [0] + presets.filter { $0 > 0 && $0 < AppConfig.tendaUnlimitedKBps }
        if current > 0 && current < AppConfig.tendaUnlimitedKBps && !values.contains(current) {
            values.append(current)
        }
        return Array(Set(values)).sorted().map { kbps in
            (NetworkFormatting.formatLimit(kbps: kbps, unit: store.speedUnit), kbps)
        }
    }

    init(device: KnownDevice) {
        self.device = device
        _name = State(initialValue: device.customName ?? "")
        _category = State(initialValue: device.category)
        _deviceModel = State(initialValue: device.deviceModel)
        _isTrusted = State(initialValue: device.isTrusted)
        _downloadLimitKBps = State(initialValue: device.savedDownloadLimitKBps >= AppConfig.tendaUnlimitedKBps ? 0 : max(0, device.savedDownloadLimitKBps))
        _uploadLimitKBps = State(initialValue: device.savedUploadLimitKBps >= AppConfig.tendaUnlimitedKBps ? 0 : max(0, device.savedUploadLimitKBps))
    }

    private var live: LiveDevice? {
        store.liveDevicesByMAC[device.macAddress]
    }

    private var currentlyBlocked: Bool {
        live?.isBlocked ?? device.isBlocked
    }

    private var displayIPAddress: String {
        if let liveIP = live?.ipAddress, !liveIP.isEmpty {
            return liveIP
        }
        return device.lastIPAddress.isEmpty ? "Offline" : device.lastIPAddress
    }

    private var existingReservation: StaticIPReservation? {
        store.staticIPReservation(forMAC: device.macAddress)
    }

    private var candidateStaticIP: String? {
        guard reserveStaticIP,
              let octet = Int(staticOctetText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        return store.dhcpPool.fullIP(forHost: octet)
    }

    private var staticIPValidationError: String? {
        guard reserveStaticIP else { return nil }
        let trimmed = staticOctetText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let octet = Int(trimmed) else {
            return "Enter a number between \(store.dhcpPool.startHost) and \(store.dhcpPool.endHost)."
        }
        if octet < store.dhcpPool.startHost || octet > store.dhcpPool.endHost {
            return "Static IP must be between \(store.dhcpPool.startHost) and \(store.dhcpPool.endHost)."
        }
        let fullIP = store.dhcpPool.fullIP(forHost: octet)
        if fullIP == store.dhcpPool.lanIP {
            return "Cannot use the router's own IP (\(store.dhcpPool.lanIP))."
        }
        if let existing = store.reservationUsingIP(fullIP, excludingMAC: device.macAddress) {
            let owner = knownDevices.first(where: { $0.macAddress == existing.macAddress })?.displayName
                ?? (existing.remark.isEmpty ? existing.macAddress : existing.remark)
            return "\(fullIP) is already reserved for \(owner)."
        }
        if existingReservation == nil && store.staticIPReservations.count >= NetworkStore.maxStaticIPReservations {
            return "Tenda supports at most \(NetworkStore.maxStaticIPReservations) static IP reservations."
        }
        return nil
    }

    private var staticIPConflictWarning: String? {
        guard reserveStaticIP,
              staticIPValidationError == nil,
              let fullIP = candidateStaticIP,
              let liveConflict = store.onlineDeviceUsingIP(fullIP, excludingMAC: device.macAddress) else {
            return nil
        }
        let owner = knownDevices.first(where: { $0.macAddress == liveConflict.macAddress })?.displayName
            ?? (liveConflict.routerRemark.isEmpty ? liveConflict.routerHostname : liveConflict.routerRemark)
        return "\(fullIP) is currently used by \(owner). Reboot the router or reconnect both devices to avoid an IP conflict."
    }

    private var staticIPPendingNote: String? {
        guard reserveStaticIP,
              staticIPValidationError == nil,
              let fullIP = candidateStaticIP,
              let liveIP = live?.ipAddress,
              !liveIP.isEmpty,
              liveIP != fullIP else {
            return nil
        }
        return "Currently \(liveIP). Takes effect when this device reconnects or after a router reboot."
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: category.symbolName)
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle((live?.isThisMac ?? false) ? Color.blue : Color.primary)
                            .frame(width: 48, height: 48)
                            .background(
                                (live?.isThisMac ?? false) ? Color.blue.opacity(0.16) : Color.primary.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )

                        TextField("", text: $name, prompt: Text(device.displayName))
                            .labelsHidden()
                            .textFieldStyle(.plain)
                            .font(.system(size: 22, weight: .bold))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowSeparator(.hidden)

                    SettingsRow("Model") {
                        AppTextField("e.g., iPhone 15 Pro, Galaxy S23", text: $deviceModel)
                            .frame(width: 220)
                    }
                    SettingsRow("Device") {
                        DropSelect(
                            "Device",
                            options: DeviceCategory.allCases.map { SelectOption($0.displayName, value: $0, symbol: $0.symbolName) },
                            selection: $category
                        )
                    }
                    SettingsRow("Trusted Device") {
                        Toggle("Trusted Device", isOn: $isTrusted)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }

                Section("Bandwidth Control") {
                    SettingsRow("Download Speed Limit") {
                        BandwidthLimitSelect(
                            activeLimitKBps: downloadLimitKBps,
                            presetsKBps: store.downloadLimitPresetsKBps,
                            unit: store.speedUnit,
                            onSelectLimit: { downloadLimitKBps = $0 }
                        )
                    }
                    SettingsRow("Upload Speed Limit") {
                        BandwidthLimitSelect(
                            activeLimitKBps: uploadLimitKBps,
                            presetsKBps: store.uploadLimitPresetsKBps,
                            unit: store.speedUnit,
                            onSelectLimit: { uploadLimitKBps = $0 }
                        )
                    }
                }

                Section("Static IP") {
                    SettingsRow("Reserve Static IP", detail: "Always assign the same local IP to this device") {
                        Toggle("Reserve Static IP", isOn: $reserveStaticIP)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    if reserveStaticIP {
                        SettingsRow(
                            "Reserved IP",
                            detail: "Range: \(store.dhcpPool.startHost) – \(store.dhcpPool.endHost)"
                        ) {
                            StaticIPOctetField(
                                prefix: store.dhcpPool.prefix,
                                octetText: $staticOctetText,
                                placeholder: "\(store.dhcpPool.startHost)"
                            )
                        }

                        if let err = staticIPValidationError {
                            Label(err, systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.red)
                        } else if let conflict = staticIPConflictWarning {
                            Label(conflict, systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.orange)
                        } else if let pending = staticIPPendingNote {
                            Label(pending, systemImage: "info.circle")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Hardware Info") {
                    SettingsRow("IP Address") {
                        CopyableField(
                            text: displayIPAddress,
                            isCopyable: displayIPAddress != "Offline" && displayIPAddress != "—",
                            font: .system(size: 13).monospacedDigit(),
                            alignment: .trailing
                        )
                    }
                    SettingsRow("MAC Address") {
                        CopyableField(
                            text: device.macAddress,
                            isCopyable: !device.macAddress.isEmpty,
                            font: .system(size: 13).monospacedDigit(),
                            alignment: .trailing
                        )
                    }
                    SettingsRow("MAC Type") {
                        Text(device.isRandomizedMAC ? "Random MAC Address" : "Device MAC Address")
                            .foregroundStyle(.secondary)
                    }
                }

                if let saveError {
                    Section {
                        Label(saveError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
            .font(.system(size: 13))

            Divider()

            HStack {
                if currentlyBlocked {
                    Button("Unblock Internet Access") {
                        toggleBlockAndClose()
                    }
                    .buttonStyle(.appButton(.secondary))
                    .disabled(isSaving)
                } else {
                    Button("Block Internet Access") {
                        toggleBlockAndClose()
                    }
                    .buttonStyle(.appButton(.secondary, tint: AppButtonStyle.dangerTint))
                    .disabled(isSaving)
                }

                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .buttonStyle(.appButton(.secondary))
                .keyboardShortcut(.cancelAction)

                Button {
                    save()
                } label: {
                    if isSaving {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Save")
                    }
                }
                .buttonStyle(.appButton(.primary))
                .keyboardShortcut(.defaultAction)
                .disabled(isSaving || staticIPValidationError != nil)
            }
            .padding(14)
        }
        .frame(width: 540, height: 610)
        .onAppear {
            initializeStaticIPState()
            Task {
                await store.refreshStaticIPsNow()
                if !hasInitializedStaticIP {
                    initializeStaticIPState()
                }
            }
        }
        .onChange(of: reserveStaticIP) { _, isOn in
            if isOn && staticOctetText.isEmpty {
                let suggested = store.suggestedHostOctet(forMAC: device.macAddress, liveIP: live?.ipAddress)
                staticOctetText = "\(suggested)"
            }
        }
    }

    private func initializeStaticIPState() {
        if let existing = existingReservation {
            reserveStaticIP = true
            staticOctetText = existing.lastOctet.map(String.init) ?? ""
            hasInitializedStaticIP = true
        } else {
            reserveStaticIP = false
            let suggested = store.suggestedHostOctet(forMAC: device.macAddress, liveIP: live?.ipAddress)
            staticOctetText = "\(suggested)"
            hasInitializedStaticIP = true
        }
    }

    private func syncStaticIPIfChanged(effectiveDisplayName: String) async throws {
        let existing = existingReservation
        if reserveStaticIP {
            guard let targetIP = candidateStaticIP else { return }
            let needsUpdate = existing == nil
                || existing?.ipAddress != targetIP
                || existing?.remark != effectiveDisplayName
            if needsUpdate {
                try await store.setStaticIP(
                    macAddress: device.macAddress,
                    ipAddress: targetIP,
                    remark: effectiveDisplayName
                )
            }
        } else if existing != nil {
            try await store.removeStaticIP(macAddress: device.macAddress)
        }
    }

    private func toggleBlockAndClose() {
        isSaving = true
        saveError = nil
        Task {
            do {
                try await store.saveDeviceChanges(
                    device: device,
                    name: name,
                    category: category,
                    deviceModel: deviceModel,
                    isTrusted: isTrusted,
                    downloadLimitKBps: downloadLimitKBps,
                    uploadLimitKBps: uploadLimitKBps,
                    isBlocked: !currentlyBlocked
                )
                dismiss()
            } catch {
                saveError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isSaving = false
        }
    }

    private func save() {
        isSaving = true
        saveError = nil
        Task {
            do {
                try await store.saveDeviceChanges(
                    device: device,
                    name: name,
                    category: category,
                    deviceModel: deviceModel,
                    isTrusted: isTrusted,
                    downloadLimitKBps: downloadLimitKBps,
                    uploadLimitKBps: uploadLimitKBps,
                    isBlocked: currentlyBlocked
                )
                let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                let effectiveName = trimmedName.isEmpty ? device.displayName : trimmedName
                try await syncStaticIPIfChanged(effectiveDisplayName: effectiveName)
                dismiss()
            } catch {
                saveError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isSaving = false
        }
    }
}
