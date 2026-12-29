import AppKit
import SwiftUI

struct RemoteAccessView: View {
    @Environment(NetworkStore.self) private var store

    @State private var accessType: RemoteAccessMode = .anyone
    @State private var customIP: String = ""
    @State private var portText: String = "8080"
    @State private var publicIP: String?
    @State private var isLoadingPublicIP = false
    @State private var didCopyURL = false
    @State private var successMessage: String?
    @State private var successDismissTask: Task<Void, Never>?

    private let accessOptions: [(title: String, value: RemoteAccessMode)] = [
        ("Anyone", .anyone),
        ("Custom", .custom)
    ]

    private var savedSettings: RemoteAccessSettings? {
        store.remoteAccessSettings
    }

    private var isEnabled: Bool {
        savedSettings?.isEnabled ?? false
    }

    private var trimmedCustomIP: String {
        customIP.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var parsedPort: Int? {
        Int(portText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var previewPort: Int {
        if let port = parsedPort, (1024...65534).contains(port) {
            return port
        }
        return savedSettings?.port ?? 8080
    }

    private var remoteURLString: String? {
        guard let publicIP, !publicIP.isEmpty else { return nil }
        return "http://\(publicIP):\(previewPort)"
    }

    private var hasChanges: Bool {
        guard let saved = savedSettings else { return false }
        let savedPort = String(saved.port)
        let ipChanged = accessType == .custom && trimmedCustomIP != saved.customIP
        return accessType != saved.accessType
            || ipChanged
            || portText.trimmingCharacters(in: .whitespacesAndNewlines) != savedPort
    }

    private var validationError: String? {
        guard let saved = savedSettings else { return nil }

        if accessType == .custom {
            guard Self.isValidPublicOrUnicastIPv4(trimmedCustomIP) else {
                return "Enter a valid IPv4 address for the allowed user."
            }
            if trimmedCustomIP == saved.lanIP {
                return "Allowed IP cannot be the same as the router's LAN IP (\(saved.lanIP))."
            }
            if Self.isInSameSubnet(trimmedCustomIP, saved.lanIP, mask: saved.lanMask) {
                return "Allowed IP cannot be in the same local network as your router (\(saved.lanIP))."
            }
        }

        guard let port = parsedPort, (1024...65534).contains(port) else {
            return "Port must be a number between 1024 and 65534."
        }

        return nil
    }

    private var cgnatWarning: String? {
        guard let saved = savedSettings else { return nil }
        let wanIP = saved.wanIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanIP.isEmpty, wanIP != "0.0.0.0", wanIP != "—" else {
            return "No active WAN IP detected on your router. Remote access requires an active internet connection."
        }

        let wanIsPrivate = Self.isPrivateOrCGNATIPv4(wanIP)
        if let publicIP, !publicIP.isEmpty, wanIP != publicIP {
            if wanIsPrivate {
                return "CGNAT or Double NAT detected: your router's WAN IP (\(wanIP)) is a private address and does not match your public IP (\(publicIP)). Connections from outside your network may not reach this router."
            }
            return "Your router's WAN IP (\(wanIP)) differs from your public IP (\(publicIP)). Connections from outside your network may not reach this router."
        }

        if wanIsPrivate {
            return "CGNAT or Double NAT detected: your router's WAN IP (\(wanIP)) is a private address, so connections from outside your network may not reach this router."
        }

        return nil
    }

    var body: some View {
        Group {
            if store.isLoadingRemoteAccess && savedSettings == nil {
                ProgressView("Loading remote access settings…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if savedSettings != nil {
                Form {
                    Section {
                        SettingsRow(
                            "Remote URL",
                            detail: "Open this link from outside your network to access Tenda Web."
                        ) {
                            HStack(spacing: 8) {
                                if isLoadingPublicIP && publicIP == nil {
                                    HStack(spacing: 6) {
                                        ProgressView()
                                            .controlSize(.small)
                                        Text("Detecting public IP…")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                    }
                                } else if let urlString = remoteURLString {
                                    CopyableField(
                                        text: urlString,
                                        font: .system(size: 12.5).monospaced(),
                                        alignment: .trailing
                                    )

                                    Button {
                                        copyURL(urlString)
                                    } label: {
                                        Image(systemName: didCopyURL ? "checkmark" : "doc.on.doc")
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(didCopyURL ? .green : .secondary)
                                            .frame(width: 16, height: 16)
                                    }
                                    .buttonStyle(.appButton(.secondary, size: .small))
                                    .help(didCopyURL ? "Copied" : "Copy URL")
                                } else {
                                    Text("Public IP unavailable")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)

                                    Button("Retry") {
                                        Task { await fetchPublicIP() }
                                    }
                                    .buttonStyle(.appButton(.secondary, size: .small))
                                }
                            }
                        }

                        if let warning = cgnatWarning {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.orange)
                                    .padding(.top, 1)
                                Text(warning)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .opacity(isEnabled ? 1 : 0.45)
                    .disabled(!isEnabled)

                    Section("Access Control") {
                        SettingsRow(
                            "Allow Internet User(s)",
                            detail: "Choose whether anyone or only one specific IP address can connect."
                        ) {
                            GlassTrack(
                                options: accessOptions,
                                selection: $accessType
                            )
                        }

                        if accessType == .custom {
                            SettingsRow(
                                "Allowed IP Address",
                                detail: "Only this public IPv4 address will be permitted to connect."
                            ) {
                                AppTextField("e.g. 203.0.113.25", text: $customIP)
                                    .frame(width: 190)
                            }
                        }

                        SettingsRow(
                            "Port",
                            detail: "External port for remote access (1024–65534)."
                        ) {
                            AppTextField("8080", text: $portText)
                                .frame(width: 110)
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
                                syncDraftFromStore()
                                clearSuccess()
                            }
                            .buttonStyle(.appButton(.secondary))
                            .disabled(!hasChanges || store.isSavingRemoteAccess)

                            Button {
                                Task { await save() }
                            } label: {
                                if store.isSavingRemoteAccess {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("Save")
                                }
                            }
                            .buttonStyle(.appButton(.primary))
                            .disabled(!hasChanges || validationError != nil || store.isSavingRemoteAccess)
                        }
                    }
                    .opacity(isEnabled ? 1 : 0.45)
                    .disabled(!isEnabled)

                    if let errorMessage = store.remoteAccessError {
                        Section {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                        }
                    }

                    if let successMessage, isEnabled {
                        Section {
                            Label(successMessage, systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                }
                .formStyle(.grouped)
                .animation(.easeInOut(duration: 0.18), value: isEnabled)
                .animation(.easeInOut(duration: 0.2), value: successMessage)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    "Unable to Load Remote Access",
                    systemImage: "globe",
                    description: Text(store.remoteAccessError ?? "Connect to your Tenda router to configure remote access.")
                )
            }
        }
        .task {
            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    await store.loadRemoteAccessSettings()
                }
                group.addTask {
                    await fetchPublicIP()
                }
            }
            syncDraftFromStore()
        }
        .onChange(of: store.remoteAccessSettings) { oldValue, newValue in
            guard let newValue else { return }
            if oldValue == nil || oldValue?.accessType != newValue.accessType {
                accessType = newValue.accessType
                customIP = newValue.customIP
                portText = String(newValue.port)
            }
        }
        .onDisappear {
            clearSuccess()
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

    private func syncDraftFromStore() {
        guard let saved = savedSettings else { return }
        accessType = saved.accessType
        customIP = saved.customIP
        portText = String(saved.port)
    }

    private func save() async {
        guard var updated = savedSettings,
              let port = parsedPort,
              validationError == nil else { return }
        clearSuccess()
        updated.accessType = accessType
        updated.customIP = accessType == .custom ? trimmedCustomIP : ""
        updated.port = port

        let didSave = await store.saveRemoteAccessSettings(updated)
        if didSave {
            syncDraftFromStore()
            showSuccess("Remote access settings updated on your router.")
        }
    }

    private func copyURL(_ urlString: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(urlString, forType: .string)
        didCopyURL = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            didCopyURL = false
        }
    }

    private func fetchPublicIP() async {
        isLoadingPublicIP = true
        defer { isLoadingPublicIP = false }

        let endpoints = [
            "https://api.ipify.org?format=text",
            "https://ifconfig.me/ip"
        ]

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 5
        let session = URLSession(configuration: config)

        for rawURL in endpoints {
            guard let url = URL(string: rawURL) else { continue }
            do {
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                      let text = String(data: data, encoding: .utf8) else { continue }
                let candidate = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if Self.parseIPv4(candidate) != nil {
                    publicIP = candidate
                    return
                }
            } catch {
                continue
            }
        }
    }

    // MARK: - IPv4 Helpers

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

    private static func isValidPublicOrUnicastIPv4(_ ip: String) -> Bool {
        guard let octets = parseIPv4(ip) else { return false }
        let first = octets[0]
        if first == 0 || first == 127 || first >= 224 { return false }
        if octets[3] == 0 || octets[3] == 255 { return false }
        return true
    }

    private static func isPrivateOrCGNATIPv4(_ ip: String) -> Bool {
        guard let octets = parseIPv4(ip) else { return false }
        let a = octets[0]
        let b = octets[1]
        if a == 10 { return true }
        if a == 172 && (16...31).contains(b) { return true }
        if a == 192 && b == 168 { return true }
        if a == 100 && (64...127).contains(b) { return true }
        return false
    }

    private static func isInSameSubnet(_ ipA: String, _ ipB: String, mask: String) -> Bool {
        guard let a = parseIPv4(ipA),
              let b = parseIPv4(ipB),
              let m = parseIPv4(mask) else { return false }
        for idx in 0..<4 {
            if (a[idx] & m[idx]) != (b[idx] & m[idx]) {
                return false
            }
        }
        return true
    }
}
