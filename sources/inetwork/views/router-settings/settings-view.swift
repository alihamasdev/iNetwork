import SwiftUI

struct SettingsView: View {
    @Environment(NetworkStore.self) private var store

    @State private var showRebootConfirm = false
    @State private var feedbackMessage: String?
    @State private var errorMessage: String?

    private let backgroundIntervalOptions: [(title: String, value: Int)] = [
        ("30 seconds", 30),
        ("60 seconds", 60),
        ("90 seconds", 90),
        ("120 seconds", 120),
        ("150 seconds", 150),
        ("180 seconds", 180)
    ]

    private let liveIntervalOptions: [(title: String, value: Double)] = [
        ("1 second", 1.0),
        ("2 seconds", 2.0),
        ("3 seconds", 3.0),
        ("4 seconds", 4.0),
        ("5 seconds", 5.0)
    ]

    var body: some View {
        PageScrollContainer {
            GroupedCard {
                CardRow {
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
                }

                CardDivider()

                CardRow {
                    SettingsRow("Reboot Router") {
                        Button("Reboot Router") {
                            showRebootConfirm = true
                        }
                        .buttonStyle(.appButton(.secondary, tint: AppButtonStyle.dangerTint))
                    }
                }
            }

            GroupedCard("Monitoring") {
                CardRow {
                    SettingsRow("New Device Alerts", detail: "Notify when an unverified device joins your Wi-Fi, even in the background.") {
                        Toggle("New Device Alerts", isOn: Binding(
                            get: { store.notifyOnUnknownDevice },
                            set: { store.notifyOnUnknownDevice = $0 }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                }

                CardDivider()

                CardRow {
                    SettingsRow("Live Refresh Interval", detail: "How often speeds and devices update while iNetwork is open.") {
                        DropSelect(
                            "Live Refresh Interval",
                            options: liveIntervalOptions,
                            selection: Binding(
                                get: { store.pollingInterval },
                                set: { store.pollingInterval = $0 }
                            )
                        )
                    }
                }

                CardDivider()

                CardRow {
                    SettingsRow("Background Check Interval", detail: "How often iNetwork checks for new devices in the background.") {
                        DropSelect(
                            "Background Check Interval",
                            options: backgroundIntervalOptions,
                            selection: Binding(
                                get: { store.backgroundPollingInterval },
                                set: { store.backgroundPollingInterval = $0 }
                            )
                        )
                    }
                }
            }

            if let feedbackMessage {
                GroupedCard {
                    CardRow {
                        Label(feedbackMessage, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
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
