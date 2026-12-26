import SwiftUI

struct AdministrationView: View {
    @Environment(NetworkStore.self) private var store

    @State private var hostInput: String = ""
    @State private var passwordInput: String = ""
    @State private var savedPassword: String = ""
    @State private var showRebootConfirm = false
    @State private var feedbackMessage: String?
    @State private var errorMessage: String?

    private var hasConnectionChanges: Bool {
        hostInput != store.routerHost || passwordInput != savedPassword
    }

    private var detectedGateway: String? {
        GatewayDiscoveryService.detectDefaultGateway()
    }

    var body: some View {
        Form {
            Section("Router Connection") {
                SettingsRow("Router IP Address", detail: "Detected from your Mac's Wi-Fi settings, or enter a repeater IP.") {
                    HStack(spacing: 8) {
                        if let detected = detectedGateway, hostInput != detected {
                            Button("Use \(detected)") {
                                hostInput = detected
                                store.resetToDetectedGateway()
                                feedbackMessage = "Switched to Wi-Fi router at \(detected)."
                                errorMessage = nil
                            }
                            .buttonStyle(.appButton(.secondary, size: .small))
                        }

                        TextField("", text: $hostInput, prompt: Text(detectedGateway ?? "192.168.0.1"))
                            .labelsHidden()
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 13).monospacedDigit())
                            .padding(.trailing, 4)
                            .frame(width: 150)
                    }
                }

                SettingsRow("Admin Password", detail: "Leave blank if no password is set on your Tenda router.") {
                    SecureField("", text: $passwordInput, prompt: Text("Optional"))
                        .labelsHidden()
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 13))
                        .padding(.trailing, 4)
                        .frame(width: 180)
                }

                HStack(spacing: 8) {
                    Spacer()
                    Button("Cancel") {
                        hostInput = store.routerHost
                        passwordInput = savedPassword
                        feedbackMessage = nil
                        errorMessage = nil
                    }
                    .buttonStyle(.appButton(.secondary))
                    .disabled(!hasConnectionChanges)

                    Button("Save") {
                        store.updateConnectionSettings(host: hostInput, password: passwordInput)
                        savedPassword = passwordInput
                        feedbackMessage = "Router connection saved."
                        errorMessage = nil
                    }
                    .buttonStyle(.appButton(.primary))
                    .disabled(!hasConnectionChanges)
                }
            }

            Section("Router Maintenance") {
                SettingsRow("Router Name") {
                    Text(store.overview.routerName)
                        .foregroundStyle(.secondary)
                }

                SettingsRow("Firmware Version") {
                    Text(store.overview.firmwareVersion)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                SettingsRow("Reboot Router") {
                    Button("Reboot Router") {
                        showRebootConfirm = true
                    }
                    .buttonStyle(.appButton(.secondary, tint: AppButtonStyle.dangerTint))
                }
            }

            if let feedbackMessage {
                Section {
                    Label(feedbackMessage, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .font(.system(size: 13))
        .onAppear {
            hostInput = store.routerHost
            let loadedPwd = KeychainService.loadPassword(account: store.routerHost) ?? ""
            passwordInput = loadedPwd
            savedPassword = loadedPwd
        }
        .alert("Reboot Tenda Router?", isPresented: $showRebootConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Reboot Now", role: .destructive) {
                Task {
                    do {
                        try await store.rebootRouter()
                        feedbackMessage = "Reboot command sent."
                        errorMessage = nil
                    } catch {
                        errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    }
                }
            }
        } message: {
            Text("All connected devices will temporarily lose Wi-Fi while the router restarts.")
        }
    }
}
