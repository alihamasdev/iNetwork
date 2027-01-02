import SwiftUI

struct WifiSettingsView: View {
    @Environment(NetworkStore.self) private var store

    @State private var settings: WifiSettings?
    @State private var originalSettings: WifiSettings?
    @State private var isLoading = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var successDismissTask: Task<Void, Never>?
    @State private var showConfirmAlert = false

    private let securityOptions: [(title: String, value: String)] = [
        ("WPA/WPA2-PSK Mixed", "wpa&wpa2"),
        ("WPA2-PSK", "wpa2-psk"),
        ("WPA-PSK", "wpa-psk"),
        ("None (Open)", "none")
    ]

    private let channelOptions: [(title: String, value: String)] = [
        ("Auto", "0"),
        ("Channel 1", "1"), ("Channel 2", "2"), ("Channel 3", "3"),
        ("Channel 4", "4"), ("Channel 5", "5"), ("Channel 6", "6"),
        ("Channel 7", "7"), ("Channel 8", "8"), ("Channel 9", "9"),
        ("Channel 10", "10"), ("Channel 11", "11")
    ]

    private let bandwidthOptions: [(title: String, value: String)] = [
        ("Auto (20/40 MHz)", "auto"),
        ("20 MHz", "20"),
        ("40 MHz", "40")
    ]

    private let powerOptions: [(title: String, value: String)] = [
        ("High", "high"),
        ("Medium", "middle"),
        ("Low", "low")
    ]

    private var hasBasicChanges: Bool {
        guard let current = settings, let original = originalSettings else { return false }
        return current.ssid != original.ssid
            || current.password != original.password
            || current.securityMode != original.securityMode
            || current.hideSSID != original.hideSSID
    }

    private var hasParameterChanges: Bool {
        guard let current = settings, let original = originalSettings else { return false }
        return current.channel != original.channel
            || current.bandwidth != original.bandwidth
            || current.powerLevel != original.powerLevel
    }

    var body: some View {
        Group {
            if isLoading && settings == nil {
                ProgressView("Loading wireless settings…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let current = settings {
                Form {
                    Section {
                        UI.SettingsRow("Wi-Fi Name") {
                            UI.Input("SSID", text: binding(\.ssid, default: current.ssid))
                                .frame(width: 220)
                        }

                        if current.securityMode != "none" {
                            UI.SettingsRow("Wi-Fi Password") {
                                UI.Input(
                                    "Password",
                                    text: binding(\.password, default: current.password),
                                    kind: .password
                                )
                                .frame(width: 220)
                            }
                        }

                        UI.SettingsRow("Security Mode", detail: "WPA2-PSK is recommended for modern devices.") {
                            UI.Select("Security Mode", options: securityOptions, selection: binding(\.securityMode, default: current.securityMode))
                        }

                        UI.SettingsRow("Hide Wi-Fi", detail: "Devices must type the network name manually to connect.") {
                            Toggle("Hide Wi-Fi", isOn: binding(\.hideSSID, default: current.hideSSID))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                        }

                        HStack(spacing: 8) {
                            Spacer()
                            UI.Button(
                                "Cancel",
                                isDisabled: !hasBasicChanges || isSaving
                            ) {
                                revertBasicChanges()
                            }

                            UI.Button(
                                "Save",
                                variant: .prominent,
                                isBusy: isSaving,
                                isDisabled: !hasBasicChanges || isSaving
                            ) {
                                showConfirmAlert = true
                            }
                        }
                    }

                    Section("Wireless Parameters") {
                        if !store.wifiRelayMode.locksWirelessChannel {
                            UI.SettingsRow("Channel", detail: "Currently active on Channel \(current.currentChannel).") {
                                UI.Select("Channel", options: channelOptions, selection: binding(\.channel, default: current.channel))
                            }

                            UI.SettingsRow("Channel Bandwidth", detail: "Currently active at \(current.currentBandwidth) MHz.") {
                                UI.Select("Channel Bandwidth", options: bandwidthOptions, selection: binding(\.bandwidth, default: current.bandwidth))
                            }
                        }

                        UI.SettingsRow("Transmit Power") {
                            UI.Select("Transmit Power", options: powerOptions, selection: binding(\.powerLevel, default: current.powerLevel))
                        }

                        HStack(spacing: 8) {
                            Spacer()
                            UI.Button(
                                "Cancel",
                                isDisabled: !hasParameterChanges || isSaving
                            ) {
                                revertParameterChanges()
                            }

                            UI.Button(
                                "Save",
                                variant: .prominent,
                                isBusy: isSaving,
                                isDisabled: !hasParameterChanges || isSaving
                            ) {
                                showConfirmAlert = true
                            }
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
                    "Unable to Load Wireless Settings",
                    systemImage: "wifi.exclamationmark",
                    description: Text(errorMessage ?? "Connect to your Tenda router to edit wireless settings.")
                )
            }
        }
        .task {
            await load()
        }
        .onDisappear {
            clearSuccess()
        }
        .alert("Save Wireless Settings?", isPresented: $showConfirmAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                Task { await save() }
            }
        } message: {
            Text("Applying wireless changes will briefly reconnect Wi-Fi devices.")
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<WifiSettings, T>, default defaultValue: T) -> Binding<T> {
        Binding(
            get: { settings?[keyPath: keyPath] ?? defaultValue },
            set: { settings?[keyPath: keyPath] = $0 }
        )
    }

    private func revertBasicChanges() {
        guard let original = originalSettings else { return }
        settings?.ssid = original.ssid
        settings?.password = original.password
        settings?.securityMode = original.securityMode
        settings?.hideSSID = original.hideSSID
    }

    private func revertParameterChanges() {
        guard let original = originalSettings else { return }
        settings?.channel = original.channel
        settings?.bandwidth = original.bandwidth
        settings?.powerLevel = original.powerLevel
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        clearSuccess()
        do {
            let loaded = try await store.localDeviceAdapter.fetchWifiSettings()
            settings = loaded
            originalSettings = loaded
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }

    private func save() async {
        guard let current = settings else { return }
        isSaving = true
        errorMessage = nil
        clearSuccess()
        do {
            try await store.localDeviceAdapter.updateWifiSettings(current)
            originalSettings = current
            showSuccess("Wireless settings updated on your router.")
            await store.refreshNow()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isSaving = false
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
}
