import SwiftUI

struct SettingsView: View {
    @Environment(NetworkStore.self) private var store

    @State private var showRebootConfirm = false
    @State private var feedbackMessage: String?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                SettingsRow("Theme", detail: "Match your Mac or choose Light or Dark.") {
                    GlassTrack(
                        options: [
                            ("System", AppAppearance.system),
                            ("Light", AppAppearance.light),
                            ("Dark", AppAppearance.dark)
                        ],
                        selection: Binding(
                            get: { store.appearance },
                            set: { store.appearance = $0 }
                        )
                    )
                    .frame(width: 220)
                }

                SettingsRow("New Device Alerts", detail: "Notify when an unverified device joins while iNetwork is open.") {
                    Toggle("New Device Alerts", isOn: Binding(
                        get: { store.notifyOnUnknownDevice },
                        set: {
                            store.notifyOnUnknownDevice = $0
                            UserDefaults.standard.set($0, forKey: "notifyOnUnknownDevice")
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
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
