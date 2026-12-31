import SwiftData
import SwiftUI

private enum SavedDeviceSortColumn: String {
    case device
    case ipAddress
    case macAddress
    case downloadLimit
    case uploadLimit
}

struct SavedDevicesView: View {
    @Environment(NetworkStore.self) private var store
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    @Binding var searchText: String
    let onSelectDevice: (KnownDevice) -> Void

    @State private var devicePendingDelete: KnownDevice?
    @State private var devicePendingBlock: KnownDevice?
    @AppStorage("savedDeviceSortColumn") private var sortColumnRaw: String = SavedDeviceSortColumn.ipAddress.rawValue
    @AppStorage("savedDeviceSortDirection") private var sortDirectionRaw: String = UI.SortDirection.ascending.rawValue

    private var sortColumn: SavedDeviceSortColumn {
        SavedDeviceSortColumn(rawValue: sortColumnRaw) ?? .ipAddress
    }

    private var sortDirection: UI.SortDirection {
        UI.SortDirection(rawValue: sortDirectionRaw) ?? .ascending
    }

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
                    || (store.staticIPByMAC[item.macAddress]?.ipAddress.lowercased().contains(q) ?? false)
                    || item.macAddress.lowercased().contains(q)
                    || (item.known.vendorName?.lowercased().contains(q) ?? false)
            }
        }
        let asc = (sortDirection == .ascending)
        return filtered.sorted { lhs, rhs in
            let order: ComparisonResult
            switch sortColumn {
            case .device:
                order = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            case .ipAddress:
                let ip0 = displayedIP(for: lhs)
                let ip1 = displayedIP(for: rhs)
                order = ip0.localizedStandardCompare(ip1)
            case .macAddress:
                order = lhs.macAddress.localizedCaseInsensitiveCompare(rhs.macAddress)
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

    private func displayedIP(for device: MergedDevice) -> String {
        if device.isOnline && !device.ipAddress.isEmpty { return device.ipAddress }
        if let res = store.staticIPByMAC[device.macAddress] { return res.ipAddress }
        return "999.999.999.999"
    }

    private func effectiveLimitSortValue(_ kbps: Int) -> Int {
        (kbps <= 0 || kbps >= AppConfig.tendaUnlimitedKBps) ? Int.max : kbps
    }

    var body: some View {
        Form {
            Section {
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
                    savedTableHeader

                    ForEach(savedDevices) { device in
                        SavedDeviceRowView(
                            device: device,
                            staticReservation: store.staticIPByMAC[device.macAddress],
                            speedUnit: store.speedUnit,
                            onEdit: { onSelectDevice(device.known) },
                            onSetLimit: { down, up in
                                Task { await store.quickSetLimit(device: device.known, downloadKBps: down, uploadKBps: up) }
                            },
                            onToggleBlock: {
                                if device.isBlocked {
                                    Task { await store.quickToggleBlock(device: device.known) }
                                } else {
                                    devicePendingBlock = device.known
                                }
                            },
                            onForget: {
                                devicePendingDelete = device.known
                            }
                        )
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var savedTableHeader: some View {
        HStack(spacing: 8) {
            UI.SortableColumnHeader(
                title: "Device",
                column: SavedDeviceSortColumn.device,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .leading,
                onSelect: applySort
            )
            .frame(minWidth: 115, maxWidth: .infinity, alignment: .leading)

            UI.SortableColumnHeader(
                title: "IP Address",
                column: SavedDeviceSortColumn.ipAddress,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 126, alignment: .center)

            UI.SortableColumnHeader(
                title: "MAC Address",
                column: SavedDeviceSortColumn.macAddress,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 154, alignment: .center)

            UI.SortableColumnHeader(
                title: "Download Limit",
                column: SavedDeviceSortColumn.downloadLimit,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 92, alignment: .center)

            UI.SortableColumnHeader(
                title: "Upload Limit",
                column: SavedDeviceSortColumn.uploadLimit,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 92, alignment: .center)

            Color.clear
                .frame(width: 26, height: 1)
        }
    }

    private func applySort(_ column: SavedDeviceSortColumn, _ direction: UI.SortDirection) {
        sortColumnRaw = column.rawValue
        sortDirectionRaw = direction.rawValue
    }
}

private struct SavedDeviceRowView: View {
    let device: MergedDevice
    let staticReservation: StaticIPReservation?
    let speedUnit: SpeedUnit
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

                        if let dotColor = statusColor {
                            Circle()
                                .fill(dotColor)
                                .frame(width: 8, height: 8)
                                .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                        }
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

            // Cell 2: Current IP Address (with Static IP pin or pending indicator)
            let displayIP = device.isOnline && !device.ipAddress.isEmpty ? device.ipAddress : "—"
            DeviceIPAddressCell(
                liveIP: displayIP,
                isOnline: device.isOnline,
                staticReservation: staticReservation
            )
            .frame(width: 126, alignment: .center)

            // Cell 3: MAC Address
            UI.CopyableField(
                text: device.macAddress,
                isCopyable: !device.macAddress.isEmpty,
                font: .system(size: 11.5).monospacedDigit(),
                alignment: .center
            )
            .frame(width: 154, alignment: .center)

            // Cell 4: Download Limit (Neutral)
            UI.BandwidthLimitSelect(
                activeLimitKBps: device.activeDownloadLimitKBps,
                presetsKBps: AppConfig.speedLimitPresetsKBps,
                unit: speedUnit,
                onSelectLimit: { newDown in
                    onSetLimit(newDown, device.activeUploadLimitKBps)
                }
            )
            .frame(width: 92, alignment: .center)

            // Cell 5: Upload Limit (Neutral)
            UI.BandwidthLimitSelect(
                activeLimitKBps: device.activeUploadLimitKBps,
                presetsKBps: AppConfig.speedLimitPresetsKBps,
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
                isThisMac: device.isThisMac,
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
        if device.isThisMac { return .blue }
        if device.isOnline { return .primary }
        return .secondary
    }

    private var statusColor: Color? {
        if device.isBlocked { return .red }
        if device.isOnline { return .green }
        return nil
    }
}
