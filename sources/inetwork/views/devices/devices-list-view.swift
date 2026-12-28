import SwiftData
import SwiftUI

struct DevicesListView: View {
    @Environment(NetworkStore.self) private var store
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    @Binding var searchText: String
    let onSelectDevice: (KnownDevice) -> Void
    let onOpenSavedDevices: () -> Void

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

    var body: some View {
        PageScrollContainer {
            // Connected
            GroupedCard {
                HStack(spacing: 8) {
                    sectionHeader(title: "Connected", count: "\(connectedDevices.count)")

                    Spacer()

                    Button(action: onOpenSavedDevices) {
                        HStack(spacing: 5) {
                            Image(systemName: "bookmark")
                                .font(.system(size: 11, weight: .medium))
                            Text("Saved Devices")
                            if !knownDevices.isEmpty {
                                Text("\(knownDevices.count)")
                                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.appButton(.secondary, size: .small))
                    .padding(.trailing, 2)
                }
            } content: {
                if connectedDevices.isEmpty {
                    emptyRow(
                        symbol: "wifi.slash",
                        text: searchText.isEmpty ? "No connected devices" : "No connected devices match “\(searchText)”"
                    )
                } else {
                    CardRow(verticalPadding: 7) {
                        connectedTableHeader
                    }
                    CardDivider()

                    ForEach(Array(connectedDevices.enumerated()), id: \.element.id) { index, device in
                        if index > 0 {
                            CardDivider()
                        }
                        CardRow(verticalPadding: 8) {
                            ConnectedDeviceRowView(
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
                                }
                            )
                        }
                    }
                }
            }

            // Blocked
            GroupedCard {
                sectionHeader(title: "Blocked", count: "\(blockedDevices.count) / 10")
            } content: {
                if blockedDevices.isEmpty {
                    emptyRow(
                        symbol: "hand.raised.slash",
                        text: "No blocked devices"
                    )
                } else {
                    ForEach(Array(blockedDevices.enumerated()), id: \.element.id) { index, device in
                        if index > 0 {
                            CardDivider()
                        }
                        CardRow(verticalPadding: 8) {
                            BlockedDeviceRowView(
                                device: device,
                                onEdit: { onSelectDevice(device.known) },
                                onUnblock: {
                                    Task { await store.quickToggleBlock(device: device.known) }
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    private var connectedTableHeader: some View {
        HStack(spacing: 8) {
            Text("Device")
                .frame(minWidth: 115, maxWidth: .infinity, alignment: .leading)

            Text("IP Address")
                .frame(width: 126, alignment: .center)

            Text("Download")
                .frame(width: 74, alignment: .center)

            Text("Upload")
                .frame(width: 74, alignment: .center)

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

private struct ConnectedDeviceRowView: View {
    let device: MergedDevice
    let speedUnit: SpeedUnit
    let downloadPresetsKBps: [Int]
    let uploadPresetsKBps: [Int]
    let onEdit: () -> Void
    let onSetLimit: (Int, Int) -> Void
    let onToggleBlock: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // Column 1: Icon + Status Dot + Name + Model
            Button(action: onEdit) {
                HStack(spacing: 10) {
                    ZStack(alignment: .bottomTrailing) {
                        Image(systemName: device.known.category.symbolName)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(width: 34, height: 34)
                            .background(
                                device.isThisMac ? Color.blue.opacity(0.16) : Color.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )

                        Circle()
                            .fill(Color.green)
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

            // Column 2: IP Address
            let displayIP = !device.ipAddress.isEmpty ? device.ipAddress : "—"
            CopyableField(
                text: displayIP,
                isCopyable: displayIP != "—",
                font: .system(size: 12).monospacedDigit(),
                alignment: .center
            )
            .frame(width: 126, alignment: .center)

            // Column 3: Live Download Speed (Green, plain value)
            Text(NetworkFormatting.formatSpeed(kbps: device.downloadSpeedKBps, unit: speedUnit))
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(.green)
                .lineLimit(1)
                .frame(width: 74, alignment: .center)

            // Column 4: Live Upload Speed (Orange, plain value)
            Text(NetworkFormatting.formatSpeed(kbps: device.uploadSpeedKBps, unit: speedUnit))
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(.orange)
                .lineLimit(1)
                .frame(width: 74, alignment: .center)

            // Column 5: Download Limit Dropdown (Neutral)
            BandwidthLimitSelect(
                activeLimitKBps: device.activeDownloadLimitKBps,
                presetsKBps: downloadPresetsKBps,
                unit: speedUnit,
                onSelectLimit: { newDown in
                    onSetLimit(newDown, device.activeUploadLimitKBps)
                }
            )
            .frame(width: 92, alignment: .center)

            // Column 6: Upload Limit Dropdown (Neutral)
            BandwidthLimitSelect(
                activeLimitKBps: device.activeUploadLimitKBps,
                presetsKBps: uploadPresetsKBps,
                unit: speedUnit,
                onSelectLimit: { newUp in
                    onSetLimit(device.activeDownloadLimitKBps, newUp)
                }
            )
            .frame(width: 92, alignment: .center)

            // Column 7: Actions Menu (Edit + Block only, no separator, no Forget)
            DeviceActionsMenu(
                macAddress: device.macAddress,
                isBlocked: false,
                onEdit: onEdit,
                onToggleBlock: onToggleBlock,
                onForget: nil
            )
            .equatable()
        }
        .padding(.vertical, 2)
    }
}

private struct BlockedDeviceRowView: View {
    let device: MergedDevice
    let onEdit: () -> Void
    let onUnblock: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onEdit) {
                HStack(spacing: 10) {
                    ZStack(alignment: .bottomTrailing) {
                        Image(systemName: device.known.category.symbolName)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.red)
                            .frame(width: 34, height: 34)
                            .background(
                                device.isThisMac ? Color.blue.opacity(0.16) : Color.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )

                        Circle()
                            .fill(Color.red)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                    }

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
                    .frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            CopyableField(
                text: device.macAddress,
                isCopyable: !device.macAddress.isEmpty,
                font: .system(size: 11.5).monospacedDigit(),
                alignment: .leading
            )
            .frame(width: 146, alignment: .leading)

            Spacer()

            Button("Unblock", action: onUnblock)
                .buttonStyle(.appButton(.secondary, size: .small))
        }
        .padding(.vertical, 2)
    }
}

struct DeviceActionsMenu: View, Equatable {
    let macAddress: String
    let isBlocked: Bool
    let canForget: Bool
    let onEdit: () -> Void
    let onToggleBlock: () -> Void
    let onForget: (() -> Void)?

    @State private var hovering = false

    init(
        macAddress: String,
        isBlocked: Bool,
        onEdit: @escaping () -> Void,
        onToggleBlock: @escaping () -> Void,
        onForget: (() -> Void)? = nil
    ) {
        self.macAddress = macAddress
        self.isBlocked = isBlocked
        self.canForget = onForget != nil
        self.onEdit = onEdit
        self.onToggleBlock = onToggleBlock
        self.onForget = onForget
    }

    nonisolated static func == (lhs: DeviceActionsMenu, rhs: DeviceActionsMenu) -> Bool {
        lhs.macAddress == rhs.macAddress
            && lhs.isBlocked == rhs.isBlocked
            && lhs.canForget == rhs.canForget
    }

    var body: some View {
        Menu {
            Button("Edit Device…", action: onEdit)

            if isBlocked {
                Button("Unblock Internet Access", action: onToggleBlock)
            } else {
                Button(role: .destructive, action: onToggleBlock) {
                    Text("Block Internet Access")
                        .foregroundStyle(.red)
                }
            }

            if let onForget {
                Button(role: .destructive, action: onForget) {
                    Text("Forget Device…")
                        .foregroundStyle(.red)
                }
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
