import SwiftData
import SwiftUI

private enum ConnectedSortColumn: String {
    case device
    case ipAddress
    case download
    case upload
    case downloadLimit
    case uploadLimit
}

struct DevicesListView: View {
    @Environment(NetworkStore.self) private var store
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    @Binding var searchText: String
    let onSelectDevice: (KnownDevice) -> Void

    @State private var devicePendingBlock: KnownDevice?
    @AppStorage("connectedSortColumn") private var sortColumnRaw: String = ConnectedSortColumn.ipAddress.rawValue
    @AppStorage("connectedSortDirection") private var sortDirectionRaw: String = UI.SortDirection.ascending.rawValue

    private var sortColumn: ConnectedSortColumn {
        ConnectedSortColumn(rawValue: sortColumnRaw) ?? .ipAddress
    }

    private var sortDirection: UI.SortDirection {
        UI.SortDirection(rawValue: sortDirectionRaw) ?? .ascending
    }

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
        Form {
            // Connected
            Section {
                if connectedDevices.isEmpty {
                    emptyRow(
                        symbol: "wifi.slash",
                        text: searchText.isEmpty ? "No connected devices" : "No connected devices match “\(searchText)”"
                    )
                } else {
                    connectedTableHeader

                    ForEach(connectedDevices) { device in
                        ConnectedDeviceRowView(
                            device: device,
                            staticReservation: store.staticIPByMAC[device.macAddress],
                            speedUnit: store.speedUnit,
                            onEdit: { onSelectDevice(device.known) },
                            onSetLimit: { down, up in
                                Task { await store.quickSetLimit(device: device.known, downloadKBps: down, uploadKBps: up) }
                            },
                            onToggleBlock: {
                                devicePendingBlock = device.known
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
                        BlockedDeviceRowView(
                            device: device,
                            onEdit: { onSelectDevice(device.known) },
                            onUnblock: {
                                Task { await store.quickToggleBlock(device: device.known) }
                            }
                        )
                    }
                }
            } header: {
                sectionHeader(title: "Blocked", count: "\(blockedDevices.count) / 10")
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert(
            "Block “\(devicePendingBlock?.displayName ?? "Device")”?",
            isPresented: Binding(
                get: { devicePendingBlock != nil },
                set: { if !$0 { devicePendingBlock = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) {
                devicePendingBlock = nil
            }
            Button("Block", role: .destructive) {
                if let target = devicePendingBlock {
                    Task { await store.quickToggleBlock(device: target) }
                }
                devicePendingBlock = nil
            }
        } message: {
            Text("This device will lose internet access until you unblock it.")
        }
    }

    private var connectedTableHeader: some View {
        HStack(spacing: 8) {
            UI.SortableColumnHeader(
                title: "Device",
                column: ConnectedSortColumn.device,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .leading,
                onSelect: applySort
            )
            .frame(minWidth: 115, maxWidth: .infinity, alignment: .leading)

            UI.SortableColumnHeader(
                title: "IP Address",
                column: ConnectedSortColumn.ipAddress,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 126, alignment: .center)

            UI.SortableColumnHeader(
                title: "Download",
                column: ConnectedSortColumn.download,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 74, alignment: .center)

            UI.SortableColumnHeader(
                title: "Upload",
                column: ConnectedSortColumn.upload,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 74, alignment: .center)

            UI.SortableColumnHeader(
                title: "Download Limit",
                column: ConnectedSortColumn.downloadLimit,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 102, alignment: .center)

            UI.SortableColumnHeader(
                title: "Upload Limit",
                column: ConnectedSortColumn.uploadLimit,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 96, alignment: .center)

            Color.clear
                .frame(width: 26, height: 1)
        }
    }

    private func applySort(_ column: ConnectedSortColumn, _ direction: UI.SortDirection) {
        sortColumnRaw = column.rawValue
        sortDirectionRaw = direction.rawValue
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
        let asc = (sortDirection == .ascending)
        return list.sorted { lhs, rhs in
            let order: ComparisonResult
            switch sortColumn {
            case .device:
                order = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            case .ipAddress:
                let ip0 = lhs.ipAddress.isEmpty ? "999.999.999.999" : lhs.ipAddress
                let ip1 = rhs.ipAddress.isEmpty ? "999.999.999.999" : rhs.ipAddress
                order = ip0.localizedStandardCompare(ip1)
            case .download:
                if lhs.downloadSpeedKBps != rhs.downloadSpeedKBps {
                    order = lhs.downloadSpeedKBps < rhs.downloadSpeedKBps ? .orderedAscending : .orderedDescending
                } else {
                    order = .orderedSame
                }
            case .upload:
                if lhs.uploadSpeedKBps != rhs.uploadSpeedKBps {
                    order = lhs.uploadSpeedKBps < rhs.uploadSpeedKBps ? .orderedAscending : .orderedDescending
                } else {
                    order = .orderedSame
                }
            case .downloadLimit:
                let v0 = effectiveLimitSortValue(lhs.activeDownloadLimitKBps)
                let v1 = effectiveLimitSortValue(rhs.activeDownloadLimitKBps)
                order = v0 == v1 ? .orderedSame : (v0 < v1 ? .orderedAscending : .orderedDescending)
            case .uploadLimit:
                let v0 = effectiveLimitSortValue(lhs.activeUploadLimitKBps)
                let v1 = effectiveLimitSortValue(rhs.activeUploadLimitKBps)
                order = v0 == v1 ? .orderedSame : (v0 < v1 ? .orderedAscending : .orderedDescending)
            }

            if order != .orderedSame {
                return asc ? (order == .orderedAscending) : (order == .orderedDescending)
            }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    private func effectiveLimitSortValue(_ kbps: Int) -> Int {
        (kbps <= 0 || kbps >= AppConfig.tendaUnlimitedKBps) ? Int.max : kbps
    }
}

private struct ConnectedDeviceRowView: View {
    let device: MergedDevice
    let staticReservation: StaticIPReservation?
    let speedUnit: SpeedUnit
    let onEdit: () -> Void
    let onSetLimit: (Int, Int) -> Void
    let onToggleBlock: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // Column 1: Icon + Status Dot + Name + Model
            Button(action: onEdit) {
                HStack(spacing: 10) {
                    Image(systemName: device.known.category.symbolName)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(device.isThisMac ? Color.blue : Color.primary)
                        .frame(width: 34, height: 34)
                        .background(
                            device.isThisMac ? Color.blue.opacity(0.16) : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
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

            // Column 2: IP Address (with Static IP pin or pending indicator)
            let displayIP = !device.ipAddress.isEmpty ? device.ipAddress : "—"
            DeviceIPAddressCell(
                liveIP: displayIP,
                isOnline: true,
                staticReservation: staticReservation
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
            UI.BandwidthLimitSelect(
                activeLimitKBps: device.activeDownloadLimitKBps,
                presetsKBps: AppConfig.speedLimitPresetsKBps,
                unit: speedUnit,
                onSelectLimit: { newDown in
                    onSetLimit(newDown, device.activeUploadLimitKBps)
                }
            )
            .frame(width: 102, alignment: .center)

            // Column 6: Upload Limit Dropdown (Neutral)
            UI.BandwidthLimitSelect(
                activeLimitKBps: device.activeUploadLimitKBps,
                presetsKBps: AppConfig.speedLimitPresetsKBps,
                unit: speedUnit,
                onSelectLimit: { newUp in
                    onSetLimit(device.activeDownloadLimitKBps, newUp)
                }
            )
            .frame(width: 96, alignment: .center)

            // Column 7: Actions Menu (Edit + Block only, no separator, no Forget)
            DeviceActionsMenu(
                macAddress: device.macAddress,
                isBlocked: false,
                isThisMac: device.isThisMac,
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
                    Image(systemName: device.known.category.symbolName)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.red)
                        .frame(width: 34, height: 34)
                        .background(
                            device.isThisMac ? Color.blue.opacity(0.16) : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )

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

            UI.CopyableField(
                text: device.macAddress,
                isCopyable: !device.macAddress.isEmpty,
                font: .system(size: 11.5).monospacedDigit(),
                alignment: .leading
            )
            .frame(width: 146, alignment: .leading)

            Spacer()

            UI.Button("Unblock", size: .small, action: onUnblock)
        }
        .padding(.vertical, 2)
    }
}

struct DeviceActionsMenu: View, Equatable {
    let macAddress: String
    let isBlocked: Bool
    let isThisMac: Bool
    let canForget: Bool
    let onEdit: () -> Void
    let onToggleBlock: () -> Void
    let onForget: (() -> Void)?

    @State private var hovering = false

    init(
        macAddress: String,
        isBlocked: Bool,
        isThisMac: Bool = false,
        onEdit: @escaping () -> Void,
        onToggleBlock: @escaping () -> Void,
        onForget: (() -> Void)? = nil
    ) {
        self.macAddress = macAddress
        self.isBlocked = isBlocked
        self.isThisMac = isThisMac
        self.canForget = onForget != nil
        self.onEdit = onEdit
        self.onToggleBlock = onToggleBlock
        self.onForget = onForget
    }

    nonisolated static func == (lhs: DeviceActionsMenu, rhs: DeviceActionsMenu) -> Bool {
        lhs.macAddress == rhs.macAddress
            && lhs.isBlocked == rhs.isBlocked
            && lhs.isThisMac == rhs.isThisMac
            && lhs.canForget == rhs.canForget
    }

    var body: some View {
        Menu {
            Button("Edit Device…", action: onEdit)

            if isBlocked {
                Button("Unblock Internet Access", action: onToggleBlock)
            } else if !isThisMac {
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
