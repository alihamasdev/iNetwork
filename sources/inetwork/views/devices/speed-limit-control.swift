import SwiftUI

struct SpeedLimitPreset: Identifiable {
    let id: Int
    let label: String
    let kbps: Int
}

struct SpeedLimitControl: View {
    let title: String
    @Binding var limitKBps: Int

    private let presets: [SpeedLimitPreset] = [
        SpeedLimitPreset(id: 0, label: "Unlimited", kbps: 0),
        SpeedLimitPreset(id: 256, label: "256 KB/s", kbps: 256),
        SpeedLimitPreset(id: 512, label: "512 KB/s", kbps: 512),
        SpeedLimitPreset(id: 1024, label: "1 MB/s", kbps: 1024),
        SpeedLimitPreset(id: 2048, label: "2 MB/s", kbps: 2048),
        SpeedLimitPreset(id: 5120, label: "5 MB/s", kbps: 5120),
        SpeedLimitPreset(id: 10240, label: "10 MB/s", kbps: 10240)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text(NetworkFormatting.formatLimit(kbps: limitKBps))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(limitKBps == 0 ? Color.secondary : Color.orange)
            }

            HStack(spacing: 6) {
                ForEach(presets) { preset in
                    let isSelected = limitKBps == preset.kbps
                    Button(preset.label) {
                        limitKBps = preset.kbps
                    }
                    .buttonStyle(.bordered)
                    .tint(isSelected ? .accentColor : .secondary)
                    .controlSize(.small)
                }
            }

            HStack(spacing: 10) {
                Slider(
                    value: Binding(
                        get: { Double(min(limitKBps, 20_480)) },
                        set: { limitKBps = Int($0.rounded()) }
                    ),
                    in: 0...20_480,
                    step: 64
                )
                TextField("KB/s", value: $limitKBps, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 78)
                    .monospacedDigit()
                Text("KB/s")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
