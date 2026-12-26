import SwiftData
import SwiftUI

struct DevicesListView: View {
    @Environment(NetworkStore.self) private var store
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    @Binding var searchText: String
    let onSelectDevice: (KnownDevice) -> Void

    @State private var devicePendingDelete: KnownDevice?

    private var allMerged: [MergedDevice] {
        let merged = store.mergedDevices(from: knownDevices)
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered: [MergedDevice]
        if q.isEmpty {
            filtered = merged
        } else {
            filtered = merged.filter { item in
                item.displayName.lowercased().contains(q)
                    || item.known.deviceModel.lowercased().contains(q)
                    || item.ipAddress.lowercased().contains(q)
                    || item.macAddress.lowercased().contains(q)
                    || (item.known.vendorName?.lowercased().contains(q) ?? false)
            }
        }
        return sortDevices(filtered)
    }

    private var connectedDevices: [MergedDevice] {
        allMerged.filter(\.isOnline)
    }

    private var blockedDevices: [MergedDevice] {
        allMerged.filter(\.isBlocked)
    }

    private var offlineDevices: [MergedDevice] {
        allMerged.filter { !$0.isOnline && !$0.isBlocked }
    }

    var body: some View {
        Form {
            // Connected
            Section {
                if connectedDevices.isEmpty {
                    emptyRow(
                        symbol: "wifi.slash",
                        text: searchText.isEmpty ? "No connected devices" : "No connected devices match “\(searchText)”"
                    )
                } else {
                    ForEach(connectedDevices) { device in
                        DeviceRowView(
                            device: device,
                            sectionKind: .connected,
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
            } header: {
                sectionHeader(title: "Connected", count: "\(connectedDevices.count)")
            }

            // Blocked
            Section {
                if blockedDevices.isEmpty {
                    emptyRow(
                        symbol: "hand.raised.slash",
                        text: "No blocked devices"
                    )
                } else {
                    ForEach(blockedDevices) { device in
                        DeviceRowView(
                            device: device,
                            sectionKind: .blocked,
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
            } header: {
                sectionHeader(title: "Blocked", count: "\(blockedDevices.count) / 10")
            }

            // Offline
            Section {
                if offlineDevices.isEmpty {
                    emptyRow(
                        symbol: "moon.zzz",
                        text: "No offline devices"
                    )
                } else {
                    ForEach(offlineDevices) { device in
                        DeviceRowView(
                            device: device,
                            sectionKind: .offline,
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
            } header: {
                sectionHeader(title: "Offline", count: "\(offlineDevices.count)")
            }
        }
        .formStyle(.grouped)
        .font(.system(size: 13))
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

    private func sectionHeader(title: String, count: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
            Text(count)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 1)
                .background(Color.primary.opacity(0.06), in: Capsule())
        }
    }

    /// At least 4 rows height (~220pt) when empty.
    private func emptyRow(symbol: String, text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    private func sortDevices(_ list: [MergedDevice]) -> [MergedDevice] {
        switch store.deviceSortMode {
        case .ipAddress:
            return list.sorted {
                let ip0 = $0.ipAddress.isEmpty ? "999.999.999.999" : $0.ipAddress
                let ip1 = $1.ipAddress.isEmpty ? "999.999.999.999" : $1.ipAddress
                let cmp = ip0.localizedStandardCompare(ip1)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        case .downloadSpeed:
            return list.sorted {
                if $0.downloadSpeedKBps != $1.downloadSpeedKBps { return $0.downloadSpeedKBps > $1.downloadSpeedKBps }
                return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        case .uploadSpeed:
            return list.sorted {
                if $0.uploadSpeedKBps != $1.uploadSpeedKBps { return $0.uploadSpeedKBps > $1.uploadSpeedKBps }
                return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        }
    }
}

private enum DeviceSectionKind {
    case connected
    case blocked
    case offline
}

private struct DeviceRowView: View {
    let device: MergedDevice
    let sectionKind: DeviceSectionKind
    let onEdit: () -> Void
    let onSetLimit: (Int, Int) -> Void
    let onToggleBlock: () -> Void
    let onForget: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: device.known.category.symbolName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(iconColor)
                    .frame(width: 34, height: 34)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                    .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
            }

            // Column 1: Name + Trusted Badge + Model underneath
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(device.displayName)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)

                    if device.known.isTrusted {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.green)
                            .help("Trusted Device")
                    }

                    if device.isThisMac {
                        badge("This Mac", color: .blue)
                    }

                    if sectionKind == .connected && (device.activeDownloadLimitKBps > 0 || device.activeUploadLimitKBps > 0) {
                        badge("↓ \(NetworkFormatting.formatLimit(kbps: device.activeDownloadLimitKBps))", color: .orange)
                    }
                }

                if !device.known.deviceModel.isEmpty {
                    Text(device.known.deviceModel)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 145, maxWidth: .infinity, alignment: .leading)

            // Column 2: IP Address
            Text(sectionKind == .connected && !device.ipAddress.isEmpty ? device.ipAddress : "—")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 100, alignment: .leading)

            // Column 3: MAC Address
            Text(device.macAddress)
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 126, alignment: .leading)

            // Column 4 & 5: Tenda-colored Speeds / Unblock-only / Offline Menu
            switch sectionKind {
            case .connected:
                HStack(spacing: 10) {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 10, weight: .semibold))
                        Text(NetworkFormatting.formatSpeed(kbps: device.downloadSpeedKBps))
                            .font(.system(size: 11.5).monospacedDigit())
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(.green)
                    .frame(width: 88, alignment: .trailing)

                    HStack(spacing: 3) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 10, weight: .semibold))
                        Text(NetworkFormatting.formatSpeed(kbps: device.uploadSpeedKBps))
                            .font(.system(size: 11.5).monospacedDigit())
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(.orange)
                    .frame(width: 88, alignment: .trailing)
                }

                DeviceActionsMenu(
                    macAddress: device.macAddress,
                    isBlocked: false,
                    onEdit: onEdit,
                    onSetLimit: onSetLimit,
                    onToggleBlock: onToggleBlock,
                    onForget: onForget
                )
                .equatable()

            case .blocked:
                // Blocked devices show ONLY the Unblock button (no ⋯ dropdown)
                Spacer()
                    .frame(width: 104)
                Button("Unblock", action: onToggleBlock)
                    .buttonStyle(.appButton(.secondary, size: .small))

            case .offline:
                // No redundant "Offline" text inside the row
                Spacer()
                    .frame(width: 186)

                DeviceActionsMenu(
                    macAddress: device.macAddress,
                    isBlocked: false,
                    onEdit: onEdit,
                    onSetLimit: onSetLimit,
                    onToggleBlock: onToggleBlock,
                    onForget: onForget
                )
                .equatable()
            }
        }
        .padding(.vertical, 2)
        .opacity(sectionKind == .offline ? 0.50 : 1.0)
    }

    private var iconColor: Color {
        switch sectionKind {
        case .blocked: .red
        case .connected: .primary
        case .offline: .secondary
        }
    }

    private var statusColor: Color {
        switch sectionKind {
        case .blocked: .red
        case .connected: .green
        case .offline: .gray
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .foregroundStyle(color)
    }
}

private struct DeviceActionsMenu: View, Equatable {
    let macAddress: String
    let isBlocked: Bool
    let onEdit: () -> Void
    let onSetLimit: (Int, Int) -> Void
    let onToggleBlock: () -> Void
    let onForget: () -> Void

    @State private var hovering = false

    nonisolated static func == (lhs: DeviceActionsMenu, rhs: DeviceActionsMenu) -> Bool {
        lhs.macAddress == rhs.macAddress && lhs.isBlocked == rhs.isBlocked
    }

    var body: some View {
        Menu {
            Button("Edit Device…", action: onEdit)

            Divider()

            Menu("Speed Limit") {
                Button("Unlimited") { onSetLimit(0, 0) }
                Divider()
                Button("128 KB/s") { onSetLimit(128, 128) }
                Button("256 KB/s") { onSetLimit(256, 256) }
                Button("512 KB/s") { onSetLimit(512, 256) }
                Button("1 MB/s") { onSetLimit(1024, 512) }
                Button("2 MB/s") { onSetLimit(2048, 1024) }
            }

            Divider()

            Button(role: .destructive, action: onToggleBlock) {
                Text("Block Internet Access")
                    .foregroundStyle(.red)
            }

            Button(role: .destructive, action: onForget) {
                Text("Forget Device…")
                    .foregroundStyle(.red)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(hovering ? 0.13 : 0.07))
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
