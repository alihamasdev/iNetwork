import SwiftUI

struct InternetSettingsView: View {
    @Environment(NetworkStore.self) private var store

    @State private var snapshot: InternetSettingsSnapshot?
    @State private var selectedType: InternetConnectionType = .pppoe
    @State private var draftProfiles: [InternetConnectionType: InternetProfileConfig] = [:]
    @State private var connectionStatus: InternetConnectionStatus?
    @State private var isLoading = false
    @State private var isSaving = false
    @State private var isCloningMAC = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var successDismissTask: Task<Void, Never>?

    private let connectionTypeOptions: [(title: String, value: InternetConnectionType)] =
        InternetConnectionType.allCases.map { ($0.displayName, $0) }

    private let addressTypeOptions: [(title: String, value: InternetAddressType)] =
        InternetAddressType.allCases.map { ($0.displayName, $0) }

    private var currentProfile: InternetProfileConfig {
        draftProfiles[selectedType] ?? snapshot?.profile(for: selectedType) ?? InternetProfileConfig(mtu: selectedType.defaultMTU)
    }

    private var savedProfileForSelectedType: InternetProfileConfig {
        snapshot?.profile(for: selectedType) ?? InternetProfileConfig(mtu: selectedType.defaultMTU)
    }

    private var hasChanges: Bool {
        guard let snapshot else { return false }
        return selectedType != snapshot.activeWanType || currentProfile != savedProfileForSelectedType
    }

    private var validationError: String? {
        guard let snapshot else { return nil }
        let profile = currentProfile

        if selectedType == .pppoe || selectedType == .pppoe2 {
            if profile.userName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "User Name is required."
            }
            if profile.password.isEmpty {
                return "Password is required."
            }
        }

        if selectedType == .pptp {
            if profile.serverAddr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "PPTP Server Address is required."
            }
            if profile.userName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "User Name is required."
            }
            if profile.password.isEmpty {
                return "Password is required."
            }
        }

        if selectedType == .l2tp {
            if profile.serverAddr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "L2TP Server Address is required."
            }
            if profile.userName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "User Name is required."
            }
            if profile.password.isEmpty {
                return "Password is required."
            }
        }

        let trimmedMTU = profile.mtu.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let mtuValue = Int(trimmedMTU), selectedType.mtuRange.contains(mtuValue) else {
            return "MTU must be between \(selectedType.mtuRange.lowerBound) and \(selectedType.mtuRange.upperBound)."
        }

        let requiresStaticFields = selectedType == .staticIP || (selectedType.supportsAddressType && profile.ipType == .manual)
        if requiresStaticFields {
            let ip = profile.staticIP.ipAddress.trimmingCharacters(in: .whitespacesAndNewlines)
            let mask = profile.staticIP.subnetMask.trimmingCharacters(in: .whitespacesAndNewlines)
            let gateway = profile.staticIP.defaultGateway.trimmingCharacters(in: .whitespacesAndNewlines)
            let dns1 = profile.staticIP.preferredDNS.trimmingCharacters(in: .whitespacesAndNewlines)
            let dns2 = profile.staticIP.alternateDNS.trimmingCharacters(in: .whitespacesAndNewlines)

            guard Self.isValidIPv4(ip) else {
                return "Enter a valid IP Address."
            }
            guard Self.isValidSubnetMask(mask) else {
                return "Enter a valid Subnet Mask."
            }
            guard Self.isValidIPv4(gateway) else {
                return "Enter a valid Default Gateway."
            }
            guard Self.isValidIPv4(dns1) else {
                return "Enter a valid Preferred DNS."
            }
            if !dns2.isEmpty && !Self.isValidIPv4(dns2) {
                return "Enter a valid Alternate DNS."
            }
            if let ipError = Self.validateIPWithMask(ip, mask: mask, label: "IP Address") {
                return ipError
            }
            if Self.isInSameSegment(ip, maskA: mask, snapshot.lanIP, maskB: snapshot.lanMask) {
                return "WAN IP and LAN IP (\(snapshot.lanIP)) cannot be in the same network segment."
            }
            if !Self.isInSameSegment(ip, maskA: mask, gateway, maskB: mask) {
                return "WAN IP and Gateway must be in the same network segment."
            }
            if ip == gateway {
                return "WAN IP and Default Gateway cannot be the same."
            }
            if selectedType != .l2tp && !dns2.isEmpty && dns1 == dns2 {
                return "Preferred DNS server and Alternate DNS server cannot be the same."
            }
        }

        return nil
    }

    var body: some View {
        Group {
            if isLoading && snapshot == nil {
                ProgressView("Loading internet settings…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let snapshot {
                Form {
                    Section {
                        SettingsRow("Connection Type") {
                            DropSelect(
                                "Connection Type",
                                options: connectionTypeOptions,
                                selection: $selectedType
                            )
                        }

                        if selectedType == .pptp {
                            SettingsRow("PPTP Server Address") {
                                AppTextField("Server Addr from ISP", text: profileBinding(\.serverAddr))
                                    .frame(width: 240)
                            }
                        }

                        if selectedType == .l2tp {
                            SettingsRow("L2TP Server Address") {
                                AppTextField("Server Addr from ISP", text: profileBinding(\.serverAddr))
                                    .frame(width: 240)
                            }
                        }

                        if selectedType == .pppoe || selectedType == .pppoe2 || selectedType == .pptp || selectedType == .l2tp {
                            SettingsRow("User Name") {
                                AppTextField("User Name from ISP", text: profileBinding(\.userName))
                                    .frame(width: 240)
                            }

                            SettingsRow("Password") {
                                AppSecureField(
                                    "Password from ISP",
                                    text: profileBinding(\.password),
                                    showRevealToggle: true
                                )
                                .frame(width: 240)
                            }
                        }

                        if selectedType == .staticIP {
                            staticIPRows
                        }

                        SettingsRow(
                            "MTU",
                            detail: "Range: \(selectedType.mtuRange.lowerBound)–\(selectedType.mtuRange.upperBound)"
                        ) {
                            AppTextField(selectedType.defaultMTU, text: profileBinding(\.mtu))
                                .frame(width: 120)
                        }

                        if selectedType == .pppoe || selectedType == .pppoe2 {
                            SettingsRow("Server Name", detail: "Optional") {
                                AppTextField("Server Name from ISP", text: profileBinding(\.serverName))
                                    .frame(width: 240)
                            }

                            SettingsRow("Service Name", detail: "Optional") {
                                AppTextField("Service Name from ISP", text: profileBinding(\.serviceName))
                                    .frame(width: 240)
                            }
                        }

                        if selectedType.supportsAddressType {
                            SettingsRow("Address Type") {
                                DropSelect(
                                    "Address Type",
                                    options: addressTypeOptions,
                                    selection: profileBinding(\.ipType)
                                )
                            }

                            if currentProfile.ipType == .manual {
                                staticIPRows
                            }
                        }

                        if selectedType == snapshot.activeWanType, let status = connectionStatus {
                            SettingsRow("Connection Status") {
                                VStack(alignment: .trailing, spacing: 6) {
                                    Text(status.message)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(statusColor(for: status.tone))
                                        .multilineTextAlignment(.trailing)
                                        .fixedSize(horizontal: false, vertical: true)

                                    if status.isCloneMacSuggested && !snapshot.hostMAC.isEmpty {
                                        Button {
                                            Task { await cloneHostMAC(snapshot.hostMAC) }
                                        } label: {
                                            if isCloningMAC {
                                                ProgressView().controlSize(.small)
                                            } else {
                                                Text("Clone MAC address")
                                            }
                                        }
                                        .buttonStyle(.appButton(.secondary, size: .small))
                                        .disabled(isCloningMAC)
                                    }
                                }
                                .frame(maxWidth: 360, alignment: .trailing)
                            }
                        }

                        if let validationError, hasChanges {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.red)
                                    .padding(.top, 1)
                                Text(validationError)
                                    .font(.callout)
                                    .foregroundStyle(.red)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        HStack(spacing: 8) {
                            Spacer()
                            Button("Cancel") {
                                revertChanges()
                                clearSuccess()
                            }
                            .buttonStyle(.appButton(.secondary))
                            .disabled(!hasChanges || isSaving)

                            Button {
                                Task { await save() }
                            } label: {
                                if isSaving {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("Save")
                                }
                            }
                            .buttonStyle(.appButton(.primary))
                            .disabled(!hasChanges || validationError != nil || isSaving)
                        }
                    }

                    if let errorMessage {
                        Section {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                        }
                    }

                    if let successMessage {
                        Section {
                            Label(successMessage, systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                }
                .formStyle(.grouped)
                .animation(.easeInOut(duration: 0.2), value: successMessage)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    "Unable to Load Internet Settings",
                    systemImage: "network.slash",
                    description: Text(errorMessage ?? "Connect to your Tenda router to edit internet settings.")
                )
            }
        }
        .task {
            await load()
            await pollConnectionStatusLoop()
        }
        .onDisappear {
            clearSuccess()
        }
    }

    @ViewBuilder
    private var staticIPRows: some View {
        SettingsRow("IP Address") {
            AppTextField("e.g. 203.0.113.10", text: staticIPBinding(\.ipAddress))
                .frame(width: 240)
        }

        SettingsRow("Subnet Mask") {
            AppTextField("e.g. 255.255.255.0", text: staticIPBinding(\.subnetMask))
                .frame(width: 240)
        }

        SettingsRow("Default Gateway") {
            AppTextField("e.g. 203.0.113.1", text: staticIPBinding(\.defaultGateway))
                .frame(width: 240)
        }

        SettingsRow("Preferred DNS") {
            AppTextField("e.g. 8.8.8.8", text: staticIPBinding(\.preferredDNS))
                .frame(width: 240)
        }

        SettingsRow("Alternate DNS", detail: "Optional") {
            AppTextField("e.g. 8.8.4.4", text: staticIPBinding(\.alternateDNS))
                .frame(width: 240)
        }
    }

    private func profileBinding<T>(_ keyPath: WritableKeyPath<InternetProfileConfig, T>) -> Binding<T> {
        Binding(
            get: { currentProfile[keyPath: keyPath] },
            set: { newValue in
                var updated = currentProfile
                updated[keyPath: keyPath] = newValue
                draftProfiles[selectedType] = updated
            }
        )
    }

    private func staticIPBinding(_ keyPath: WritableKeyPath<InternetManualIPSettings, String>) -> Binding<String> {
        Binding(
            get: { currentProfile.staticIP[keyPath: keyPath] },
            set: { newValue in
                var updated = currentProfile
                updated.staticIP[keyPath: keyPath] = newValue
                draftProfiles[selectedType] = updated
            }
        )
    }

    private func statusColor(for tone: InternetConnectionStatus.Tone) -> Color {
        switch tone {
        case .connected: .green
        case .connecting: .accentColor
        case .error: .red
        }
    }

    private func revertChanges() {
        guard let snapshot else { return }
        selectedType = snapshot.activeWanType
        draftProfiles = snapshot.profiles
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        clearSuccess()
        do {
            let loaded = try await store.activeAdapter.fetchInternetSettings()
            snapshot = loaded
            selectedType = loaded.activeWanType
            draftProfiles = loaded.profiles
            connectionStatus = loaded.connectionStatus
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }

    private func pollConnectionStatusLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            guard snapshot != nil else { continue }
            if let latest = try? await store.activeAdapter.fetchInternetConnectionStatus() {
                connectionStatus = latest
            }
        }
    }

    private func save() async {
        guard var currentSnapshot = snapshot, validationError == nil else { return }
        let profileToSave = currentProfile
        isSaving = true
        errorMessage = nil
        clearSuccess()
        defer { isSaving = false }

        do {
            try await store.activeAdapter.updateInternetSettings(type: selectedType, profile: profileToSave)
            currentSnapshot.activeWanType = selectedType
            currentSnapshot.profiles[selectedType] = profileToSave
            snapshot = currentSnapshot
            draftProfiles[selectedType] = profileToSave
            showSuccess("Internet settings updated on your router.")
            if let latestStatus = try? await store.activeAdapter.fetchInternetConnectionStatus() {
                connectionStatus = latestStatus
            }
            await store.refreshNow()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func cloneHostMAC(_ mac: String) async {
        isCloningMAC = true
        errorMessage = nil
        defer { isCloningMAC = false }
        do {
            try await store.activeAdapter.cloneHostMAC(mac)
            showSuccess("The MAC address is cloned successfully. It will take effect in 30 seconds.")
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func showSuccess(_ message: String) {
        successDismissTask?.cancel()
        successMessage = message
        successDismissTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            successMessage = nil
        }
    }

    private func clearSuccess() {
        successDismissTask?.cancel()
        successDismissTask = nil
        successMessage = nil
    }

    // MARK: - IPv4 Validation Helpers

    private static func parseIPv4(_ ip: String) -> [UInt8]? {
        let parts = ip.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var octets: [UInt8] = []
        octets.reserveCapacity(4)
        for part in parts {
            guard !part.isEmpty,
                  part.allSatisfy(\.isASCII),
                  part.allSatisfy(\.isNumber),
                  let value = UInt8(part) else {
                return nil
            }
            if part.count > 1 && part.first == "0" {
                return nil
            }
            octets.append(value)
        }
        return octets
    }

    private static func isValidIPv4(_ ip: String) -> Bool {
        guard let octets = parseIPv4(ip) else { return false }
        return octets[0] != 0 && octets[0] != 127 && octets[0] < 224
    }

    private static func isValidSubnetMask(_ mask: String) -> Bool {
        guard let octets = parseIPv4(mask) else { return false }
        let value = (UInt32(octets[0]) << 24)
            | (UInt32(octets[1]) << 16)
            | (UInt32(octets[2]) << 8)
            | UInt32(octets[3])
        guard value != 0, value != UInt32.max else { return false }
        let inverted = ~value
        return (inverted & (inverted &+ 1)) == 0
    }

    private static func validateIPWithMask(_ ip: String, mask: String, label: String) -> String? {
        guard let ipOctets = parseIPv4(ip), let maskOctets = parseIPv4(mask) else { return nil }
        var netBitsNonZero = false
        var hostBitsNonZero = false
        var allBroadcast = true
        for i in 0..<4 {
            let inv = 255 - maskOctets[i]
            if (ipOctets[i] & maskOctets[i]) != 0 { netBitsNonZero = true }
            if (ipOctets[i] & inv) != 0 { hostBitsNonZero = true }
            if (ipOctets[i] | maskOctets[i]) != 255 { allBroadcast = false }
        }
        if !netBitsNonZero || !hostBitsNonZero {
            return "\(label) cannot be a network segment."
        }
        if allBroadcast {
            return "\(label) cannot be a broadcast address."
        }
        return nil
    }

    private static func isInSameSegment(_ ipA: String, maskA: String, _ ipB: String, maskB: String) -> Bool {
        guard let a = parseIPv4(ipA),
              let b = parseIPv4(ipB),
              let mA = parseIPv4(maskA),
              let mB = parseIPv4(maskB) else { return false }
        var mask = mA
        for i in 0..<4 {
            if mA[i] != mB[i] {
                mask = (mA[i] & mB[i]) == mA[i] ? mA : mB
                break
            }
        }
        for i in 0..<4 {
            if (a[i] & mask[i]) != (b[i] & mask[i]) {
                return false
            }
        }
        return true
    }
}
