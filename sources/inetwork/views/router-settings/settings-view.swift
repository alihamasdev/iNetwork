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
            GroupedCard("Speed & Limits") {
                CardRow {
                    SettingsRow(
                        "Speed Unit",
                        detail: "128 KB/s = 1 Mb/s  ·  1024 KB/s = 1 MB/s"
                    ) {
                        GlassTrack(
                            options: [
                                ("Mixed", SpeedUnit.mixed),
                                ("KB/s", SpeedUnit.kBps),
                                ("Mb/s", SpeedUnit.mbps)
                            ],
                            selection: Binding(
                                get: { store.speedUnit },
                                set: { store.speedUnit = $0 }
                            )
                        )
                        .frame(width: 220)
                    }
                }

                CardDivider()

                CardRow {
                    SpeedLimitPresetsRow(
                        title: "Download Speed Limits",
                        unit: store.speedUnit,
                        presets: Binding(
                            get: { store.downloadLimitPresetsKBps },
                            set: { store.downloadLimitPresetsKBps = $0 }
                        )
                    )
                }

                CardDivider()

                CardRow {
                    SpeedLimitPresetsRow(
                        title: "Upload Speed Limits",
                        unit: store.speedUnit,
                        presets: Binding(
                            get: { store.uploadLimitPresetsKBps },
                            set: { store.uploadLimitPresetsKBps = $0 }
                        )
                    )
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

private struct SpeedLimitPresetsRow: View {
    let title: String
    let unit: SpeedUnit
    @Binding var presets: [Int]

    @State private var draftKBps: String = ""

    private var parsedDraftValue: Int? {
        let trimmed = draftKBps.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), value > 0, value < AppConfig.tendaUnlimitedKBps else {
            return nil
        }
        return value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    AppTextField("64", text: $draftKBps, alignment: .trailing, suffix: "KB/s")
                        .frame(width: 96)
                        .onSubmit { addPreset() }

                    Button("Add") {
                        addPreset()
                    }
                    .buttonStyle(.appButton(.secondary, size: .small))
                    .disabled(parsedDraftValue == nil)
                }
            }

            if !presets.isEmpty {
                PresetChipsFlow(spacing: 6) {
                    ForEach(presets, id: \.self) { kbps in
                        HStack(spacing: 5) {
                            Text(NetworkFormatting.formatLimit(kbps: kbps, unit: unit))
                                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(.primary)

                            Button {
                                removePreset(kbps)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Remove preset")
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                }
            }
        }
    }

    private func addPreset() {
        guard let value = parsedDraftValue else { return }
        if !presets.contains(value) {
            presets = (presets + [value]).sorted()
        }
        draftKBps = ""
    }

    private func removePreset(_ kbps: Int) {
        presets.removeAll { $0 == kbps }
    }
}

private struct PresetChipsFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .greatestFiniteMagnitude
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }

        return CGSize(width: proposal.width ?? x, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
