import SwiftUI

struct WifiSettingsView: View {
    @Environment(NetworkStore.self) private var store

    @State private var settings: WifiSettings?
    @State private var isLoading = false
    @State private var isSaving = false
    @State private var showPassword = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var showConfirmAlert = false

    private let securityModes = [
        ("wpa2-psk", "WPA2-PSK (Recommended)"),
        ("wpawpa2-psk", "WPA/WPA2-PSK Mixed"),
        ("none", "None (Open Network)")
    ]

    private let channels = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11"]

    var body: some View {
        Group {
            if isLoading && settings == nil {
                ProgressView("Loading Wi-Fi settings from router…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let current = settings {
                Form {
                    Section("Wireless Network") {
                        Toggle("Enable Wi-Fi Radio", isOn: binding(\.isEnabled, default: current.isEnabled))
                        TextField("Wi-Fi Name (SSID)", text: binding(\.ssid, default: current.ssid))
                        Toggle("Hide Wi-Fi Network Name", isOn: binding(\.hideSSID, default: current.hideSSID))

                        Picker("Security Mode", selection: binding(\.securityMode, default: current.securityMode)) {
                            ForEach(securityModes, id: \.0) { value, label in
                                Text(label).tag(value)
                            }
                        }

                        if current.securityMode != "none" {
                            HStack {
                                if showPassword {
                                    TextField("Wi-Fi Password", text: binding(\.password, default: current.password))
                                } else {
                                    SecureField("Wi-Fi Password", text: binding(\.password, default: current.password))
                                }
                                Button {
                                    showPassword.toggle()
                                } label: {
                                    Image(systemName: showPassword ? "eye.slash" : "eye")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }

                    Section("Radio & Channel") {
                        Picker("Channel", selection: binding(\.channel, default: current.channel)) {
                            ForEach(channels, id: \.self) { ch in
                                Text(ch == "0" ? "Auto" : "Channel \(ch)").tag(ch)
                            }
                        }
                        LabeledContent("Active Channel", value: "Channel \(current.currentChannel)")

                        Picker("Channel Bandwidth", selection: binding(\.bandwidth, default: current.bandwidth)) {
                            Text("Auto (20/40 MHz)").tag("auto")
                            Text("20 MHz").tag("20")
                            Text("40 MHz").tag("40")
                        }
                        LabeledContent("Active Bandwidth", value: "\(current.currentBandwidth) MHz")

                        Picker("Transmit Power", selection: binding(\.powerLevel, default: current.powerLevel)) {
                            Text("High").tag("high")
                            Text("Medium").tag("middle")
                            Text("Low").tag("low")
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

                    Section {
                        HStack {
                            Button("Reload from Router") {
                                Task { await load() }
                            }
                            .disabled(isLoading || isSaving)

                            Spacer()

                            Button {
                                showConfirmAlert = true
                            } label: {
                                if isSaving {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("Apply Wi-Fi Settings")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isSaving)
                        }
                    }
                }
                .formStyle(.grouped)
            } else {
                ContentUnavailableView(
                    "Unable to Load Wi-Fi Settings",
                    systemImage: "wifi.exclamationmark",
                    description: Text(errorMessage ?? "Connect to your Tenda router to view and edit Wi-Fi settings.")
                )
            }
        }
        .task {
            await load()
        }
        .alert("Apply Wi-Fi Changes?", isPresented: $showConfirmAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Apply") {
                Task { await save() }
            }
        } message: {
            Text("Updating Wi-Fi settings will briefly disconnect wireless devices while the router restarts its Wi-Fi radio.")
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<WifiSettings, T>, default defaultValue: T) -> Binding<T> {
        Binding(
            get: { settings?[keyPath: keyPath] ?? defaultValue },
            set: { newValue in
                settings?[keyPath: keyPath] = newValue
            }
        )
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        successMessage = nil
        do {
            settings = try await store.activeAdapter.fetchWifiSettings()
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
            successMessage = "Wi-Fi settings saved to router."
            await store.refreshNow()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isSaving = false
    }
}
