import SwiftData
import SwiftUI

struct SavedDevicesView: View {
    @Environment(NetworkStore.self) private var store
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    @Binding var searchText: String
    let onSelectDevice: (KnownDevice) -> Void

    @State private var devicePendingDelete: KnownDevice?

    private var savedDevices: [MergedDevice] {
        let merged = store.mergedDevices(from: knownDevices)
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered: [MergedDevice]
        if q.isEmpty {
            filtered = merged
        } else {
            filtered = merged.filter { item in
                item.displayName.lowercased().contains(q)
                    || item.known.deviceModel.lowercased().contains(q)
                    || (item.isOnline && item.ipAddress.lowercased().contains(q))
                    || item.macAddress.lowercased().contains(q)
                    || (item.known.vendorName?.lowercased().contains(q) ?? false)
            }
        }
        return filtered.sorted { lhs, rhs in
            if lhs.isOnline != rhs.isOnline { return lhs.isOnline }
            if lhs.isBlocked != rhs.isBlocked { return !lhs.isBlocked }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    var body: some View {
        PageScrollContainer {
            GroupedCard {
                if savedDevices.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "bookmark.slash")
                            .font(.system(size: 24, weight: .regular))
                            .foregroundStyle(.tertiary)
                        Text(searchText.isEmpty ? "No saved devices" : "No saved devices match “\(searchText)”")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220)
                } else {
                    CardRow(verticalPadding: 7) {
                        savedTableHeader
                    }
                    CardDivider()

                    ForEach(Array(savedDevices.enumerated()), id: \.element.id) { index, device in
                        if index > 0 {
                            CardDivider()
                        }
                        CardRow(verticalPadding: 8) {
                            SavedDeviceRowView(
                                device: device,
                                speedUnit: store.speedUnit,
                                downloadPresetsKBps: store.downloadLimitPresetsKBps,
                                uploadPresetsKBps: store.uploadLimitPresetsKBps,
                                onEdit: { onSelectDevice(device.known) },
                                onSetLimit: { down, up in
                                    Task { await store.quickSetLimit(device: device.known, downloadKBps: down, uploadKBps: up) }
                                },
                                onToggleBlock: {
                                    Task { await store.quickToggleBlock(device: device.known) }
                                },
                                onForget: {
                                    devicePendingDelete = device.known
                                }
                            )
                        }
                    }
                }
            }
        }
        .alert(
            "Forget “\(devicePendingDelete?.displayName ?? "Device")”?",
            isPresented: Binding(
                get: { devicePendingDelete != nil },
                set: { if !$0 { devicePendingDelete = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) {
                devicePendingDelete = nil
            }
            Button("Forget", role: .destructive) {
                if let target = devicePendingDelete {
                    store.deleteDevice(target)
                }
                devicePendingDelete = nil
            }
        } message: {
            if let target = devicePendingDelete {
                Text("This removes the saved record for \(target.macAddress) from iNetwork.")
            }
        }
    }

    private var savedTableHeader: some View {
        HStack(spacing: 8) {
            Text("Device")
                .frame(minWidth: 115, maxWidth: .infinity, alignment: .leading)

            Text("IP Address")
                .frame(width: 126, alignment: .center)

            Text("MAC Address")
                .frame(width: 154, alignment: .center)

            Text("Download Limit")
                .frame(width: 92, alignment: .center)

            Text("Upload Limit")
                .frame(width: 92, alignment: .center)

            Color.clear
                .frame(width: 26, height: 1)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary)
    }
}

private struct SavedDeviceRowView: View {
    let device: MergedDevice
    let speedUnit: SpeedUnit
    let downloadPresetsKBps: [Int]
    let uploadPresetsKBps: [Int]
    let onEdit: () -> Void
    let onSetLimit: (Int, Int) -> Void
    let onToggleBlock: () -> Void
    let onForget: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // Cell 1: Icon + Status Dot + Name + Model
            Button(action: onEdit) {
                HStack(spacing: 10) {
                    ZStack(alignment: .bottomTrailing) {
                        Image(systemName: device.known.category.symbolName)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(iconColor)
                            .frame(width: 34, height: 34)
                            .background(
                                device.isThisMac ? Color.blue.opacity(0.16) : Color.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )

                        Circle()
                            .fill(statusColor)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                    }
                    .help(device.isThisMac ? "This Mac" : "")

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(device.displayName)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            if device.known.isTrusted {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.green)
                                    .help("Trusted Device")
                            }
                        }

                        if !device.known.deviceModel.isEmpty {
                            Text(device.known.deviceModel)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(minWidth: 71, maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(minWidth: 115, maxWidth: .infinity, alignment: .leading)

            // Cell 2: Current IP Address (only if connected)
            let displayIP = device.isOnline && !device.ipAddress.isEmpty ? device.ipAddress : "—"
            CopyableField(
                text: displayIP,
                isCopyable: displayIP != "—",
                font: .system(size: 12).monospacedDigit(),
                alignment: .center
            )
            .frame(width: 126, alignment: .center)

            // Cell 3: MAC Address
            CopyableField(
                text: device.macAddress,
                isCopyable: !device.macAddress.isEmpty,
                font: .system(size: 11.5).monospacedDigit(),
                alignment: .center
            )
            .frame(width: 154, alignment: .center)

            // Cell 4: Download Limit (Neutral)
            BandwidthLimitSelect(
                activeLimitKBps: device.activeDownloadLimitKBps,
                presetsKBps: downloadPresetsKBps,
                unit: speedUnit,
                onSelectLimit: { newDown in
                    onSetLimit(newDown, device.activeUploadLimitKBps)
                }
            )
            .frame(width: 92, alignment: .center)

            // Cell 5: Upload Limit (Neutral)
            BandwidthLimitSelect(
                activeLimitKBps: device.activeUploadLimitKBps,
                presetsKBps: uploadPresetsKBps,
                unit: speedUnit,
                onSelectLimit: { newUp in
                    onSetLimit(device.activeDownloadLimitKBps, newUp)
                }
            )
            .frame(width: 92, alignment: .center)

            // Cell 6: Actions Dropdown (Edit, Block/Unblock, Forget)
            DeviceActionsMenu(
                macAddress: device.macAddress,
                isBlocked: device.isBlocked,
                onEdit: onEdit,
                onToggleBlock: onToggleBlock,
                onForget: onForget
            )
            .equatable()
        }
        .padding(.vertical, 2)
    }

    private var iconColor: Color {
        if device.isBlocked { return .red }
        if device.isOnline { return .primary }
        return .secondary
    }

    private var statusColor: Color {
        if device.isBlocked { return .red }
        if device.isOnline { return .green }
        return .gray
    }
}
