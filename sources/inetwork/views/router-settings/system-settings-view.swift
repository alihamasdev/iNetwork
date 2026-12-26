import AppKit
import SwiftUI

struct SystemSettingsView: View {
    @Environment(NetworkStore.self) private var store

    @State private var hostInput: String = ""
    @State private var passwordInput: String = ""
    @State private var selectedAdapter: RouterAdapterKind = .tendaF3
    @State private var showRebootConfirm = false
    @State private var actionFeedback: String?
    @State private var actionError: String?

    var body: some View {
        Form {
            Section("Router Connection") {
                Picker("Router Mode", selection: $selectedAdapter) {
                    ForEach(RouterAdapterKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }

                TextField("Router Gateway IP", text: $hostInput, prompt: Text("192.168.0.1"))
                SecureField("Admin Password (leave blank if none)", text: $passwordInput)

                HStack {
                    Button("Save & Reconnect") {
                        store.updateConnectionSettings(
                            host: hostInput,
                            password: passwordInput,
                            kind: selectedAdapter
                        )
                        actionFeedback = "Connection settings saved."
                        actionError = nil
                    }
                    .buttonStyle(.borderedProminent)

                    Spacer()

                    if let url = URL(string: "http://\(store.routerHost)") {
                        Button("Open Web Admin") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }

            Section("App & Menu Bar Preferences") {
                Toggle("Show live ↓/↑ speeds in macOS Menu Bar", isOn: Binding(
                    get: { store.showSpeedsInMenuBar },
                    set: {
                        store.showSpeedsInMenuBar = $0
                        UserDefaults.standard.set($0, forKey: "showSpeedsInMenuBar")
                    }
                ))

                Toggle("Notify when an unknown device joins Wi-Fi", isOn: Binding(
                    get: { store.notifyOnUnknownDevice },
                    set: {
                        store.notifyOnUnknownDevice = $0
                        UserDefaults.standard.set($0, forKey: "notifyOnUnknownDevice")
                    }
                ))

                HStack {
                    Text("Polling Interval")
                    Spacer()
                    Slider(value: Binding(
                        get: { store.pollingInterval },
                        set: { store.pollingInterval = $0 }
                    ), in: 1.5...10.0, step: 0.5)
                    .frame(width: 180)
                    Text(String(format: "%.1fs", store.pollingInterval))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .trailing)
                }
            }

            Section("Router Maintenance") {
                LabeledContent("Router Model / Name", value: store.overview.routerName)
                LabeledContent("Firmware Version", value: store.overview.firmwareVersion)
                LabeledContent("Uptime", value: NetworkFormatting.formatUptime(seconds: store.overview.uptimeSeconds))

                Button("Reboot Router…", role: .destructive) {
                    showRebootConfirm = true
                }
            }

            if let actionFeedback {
                Section {
                    Label(actionFeedback, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }

            if let actionError {
                Section {
                    Label(actionError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            hostInput = store.routerHost
            selectedAdapter = store.adapterKind
            passwordInput = KeychainService.loadPassword(account: store.routerHost) ?? ""
        }
        .alert("Reboot Tenda Router?", isPresented: $showRebootConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Reboot Now", role: .destructive) {
                Task {
                    do {
                        try await store.rebootRouter()
                        actionFeedback = "Reboot command sent. Your saved device names will auto-restore when the router comes back online."
                        actionError = nil
                    } catch {
                        actionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    }
                }
            }
        } message: {
            Text("All devices will disconnect from Wi-Fi for about 30–60 seconds while the router restarts.")
        }
    }
}
