import SwiftData
import SwiftUI

struct AccessControlView: View {
    @Environment(NetworkStore.self) private var store
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    private var blockedDevices: [MergedDevice] {
        store.mergedDevices(from: knownDevices).filter(\.isBlocked)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Blacklist & Blocked Devices")
                        .font(.headline)
                    Text("Blocked devices cannot access the internet through your Tenda router.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(blockedDevices.count) blocked")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(blockedDevices.isEmpty ? Color.secondary : Color.red)
            }
            .padding(16)

            Divider()

            if blockedDevices.isEmpty {
                ContentUnavailableView(
                    "No Blocked Devices",
                    systemImage: "checkmark.shield",
                    description: Text("All known devices are currently allowed to access the internet. You can block any device from the Devices tab.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(blockedDevices) { device in
                    HStack(spacing: 12) {
                        Image(systemName: device.known.category.symbolName)
                            .font(.title3)
                            .foregroundStyle(.red)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.displayName)
                                .font(.body.weight(.semibold))
                            Text(device.macAddress)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button("Unblock") {
                            Task { await store.quickToggleBlock(device: device.known) }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
    }
}
