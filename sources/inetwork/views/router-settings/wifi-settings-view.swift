import SwiftUI

struct WifiSettingsView: View {
    @Environment(NetworkStore.self) private var store

    @State private var settings: WifiSettings?
    @State private var originalSettings: WifiSettings?
    @State private var isLoading = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var showConfirmAlert = false

    private let securityOptions: [(title: String, value: String)] = [
        ("WPA2-PSK", "wpa2-psk"),
        ("WPA/WPA2-PSK", "wpawpa2-psk"),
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
                PageScrollContainer {
                    GroupedCard {
                        CardRow {
                            SettingsRow("Wi-Fi Name", detail: "The network name visible to devices.") {
                                AppTextField("SSID", text: binding(\.ssid, default: current.ssid))
                                    .frame(width: 220)
                            }
                        }

                        if current.securityMode != "none" {
                            CardDivider()
                            CardRow {
                                SettingsRow("Wi-Fi Password", detail: "Required to connect to this Wi-Fi network.") {
                                    AppSecureField(
                                        "Password",
                                        text: binding(\.password, default: current.password),
                                        showRevealToggle: true
                                    )
                                    .frame(width: 220)
                                }
                            }
                        }

                        CardDivider()
                        CardRow {
                            SettingsRow("Security Mode", detail: "WPA2-PSK is recommended for modern devices.") {
                                DropSelect("Security Mode", options: securityOptions, selection: binding(\.securityMode, default: current.securityMode))
                            }
                        }

                        CardDivider()
                        CardRow {
                            SettingsRow("Hide Wi-Fi", detail: "Devices must type the network name manually to connect.") {
                                Toggle("Hide Wi-Fi", isOn: binding(\.hideSSID, default: current.hideSSID))
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                            }
                        }

                        CardDivider()
                        CardRow {
                            HStack(spacing: 8) {
                                Spacer()
                                Button("Cancel") {
                                    revertBasicChanges()
                                }
                                .buttonStyle(.appButton(.secondary))
                                .disabled(!hasBasicChanges || isSaving)

                                Button {
                                    showConfirmAlert = true
                                } label: {
                                    if isSaving {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Text("Save")
                                    }
                                }
                                .buttonStyle(.appButton(.primary))
                                .disabled(!hasBasicChanges || isSaving)
                            }
                        }
                    }

                    GroupedCard("Wireless Parameters") {
                        CardRow {
                            SettingsRow("Channel", detail: "Currently active on Channel \(current.currentChannel).") {
                                DropSelect("Channel", options: channelOptions, selection: binding(\.channel, default: current.channel))
                            }
                        }
                        CardDivider()
                        CardRow {
                            SettingsRow("Channel Bandwidth", detail: "Currently active at \(current.currentBandwidth) MHz.") {
                                DropSelect("Channel Bandwidth", options: bandwidthOptions, selection: binding(\.bandwidth, default: current.bandwidth))
                            }
                        }
                        CardDivider()
                        CardRow {
                            SettingsRow("Transmit Power", detail: "Signal strength broadcast by the router.") {
                                DropSelect("Transmit Power", options: powerOptions, selection: binding(\.powerLevel, default: current.powerLevel))
                            }
                        }
                        CardDivider()
                        CardRow {
                            HStack(spacing: 8) {
                                Spacer()
                                Button("Cancel") {
                                    revertParameterChanges()
                                }
                                .buttonStyle(.appButton(.secondary))
                                .disabled(!hasParameterChanges || isSaving)

                                Button {
                                    showConfirmAlert = true
                                } label: {
                                    if isSaving {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Text("Save")
                                    }
                                }
                                .buttonStyle(.appButton(.primary))
                                .disabled(!hasParameterChanges || isSaving)
                            }
                        }
                    }

                    if let errorMessage {
                        GroupedCard {
                            CardRow {
                                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.red)
                            }
                        }
                    }

                    if let successMessage {
                        GroupedCard {
                            CardRow {
                                Label(successMessage, systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                }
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
        successMessage = nil
        do {
            let loaded = try await store.activeAdapter.fetchWifiSettings()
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
        successMessage = nil
        do {
            try await store.activeAdapter.updateWifiSettings(current)
            originalSettings = current
            successMessage = "Wireless settings updated on your router."
            await store.refreshNow()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isSaving = false
    }
}
