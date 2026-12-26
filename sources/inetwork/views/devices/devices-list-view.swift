import SwiftData
import SwiftUI

enum DeviceFilterMode: String, CaseIterable, Identifiable {
    case online = "Online"
    case all = "All Remembered"
    case limited = "Limited"
    case blocked = "Blocked"

    var id: String { rawValue }
}

enum DeviceSortMode: String, CaseIterable, Identifiable {
    case speed = "Live Speed"
    case name = "Name"
    case lastSeen = "Last Seen"

    var id: String { rawValue }
}

struct DevicesListView: View {
    @Environment(NetworkStore.self) private var store
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    let onSelectDevice: (KnownDevice) -> Void

    @State private var searchText = ""
    @State private var filterMode: DeviceFilterMode = .online
    @State private var sortMode: DeviceSortMode = .speed
    @State private var devicePendingDelete: KnownDevice?

    private var filteredDevices: [MergedDevice] {
        let merged = store.mergedDevices(from: knownDevices)

        let byFilter = merged.filter { item in
            switch filterMode {
            case .online: item.isOnline
            case .all: true
            case .limited: item.activeDownloadLimitKBps > 0 || item.activeUploadLimitKBps > 0
            case .blocked: item.isBlocked
            }
        }

        let bySearch = byFilter.filter { item in
            guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return true }
            let q = searchText.lowercased()
            return item.displayName.lowercased().contains(q)
                || item.known.deviceModel.lowercased().contains(q)
                || item.ipAddress.lowercased().contains(q)
                || item.macAddress.lowercased().contains(q)
                || (item.known.vendorName?.lowercased().contains(q) ?? false)
        }

        switch sortMode {
        case .speed:
            return bySearch.sorted {
                let s0 = $0.downloadSpeedKBps + $0.uploadSpeedKBps
                let s1 = $1.downloadSpeedKBps + $1.uploadSpeedKBps
                if s0 != s1 { return s0 > s1 }
                return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        case .name:
            return bySearch.sorted {
                $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        case .lastSeen:
            return bySearch.sorted { $0.known.lastSeenAt > $1.known.lastSeenAt }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbarBar
            Divider()

            if filteredDevices.isEmpty {
                ContentUnavailableView(
                    "No Devices Match",
                    systemImage: "wifi.exclamationmark",
                    description: Text("Try switching filters or clearing your search query.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(filteredDevices) { device in
                        deviceRow(device)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                onSelectDevice(device.known)
                            }
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
        .navigationTitle("Devices")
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

    private var toolbarBar: some View {
        HStack(spacing: 12) {
            Picker("Filter", selection: $filterMode) {
                ForEach(DeviceFilterMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 380)

            Spacer()

            Picker("Sort", selection: $sortMode) {
                ForEach(DeviceSortMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .frame(width: 150)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search name, model, IP, MAC…", text: $searchText)
                    .textFieldStyle(.plain)
                    .frame(width: 200)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func deviceRow(_ device: MergedDevice) -> some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: device.known.category.symbolName)
                    .font(.title2)
                    .foregroundStyle(deviceIconColor(for: device))
                    .frame(width: 34, height: 34)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))

                Circle()
                    .fill(deviceStatusColor(for: device))
                    .frame(width: 9, height: 9)
                    .overlay(Circle().stroke(.background, lineWidth: 1.5))
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(device.displayName)
                        .font(.body.weight(.semibold))

                    if device.isThisMac {
                        badge("This Mac", color: .blue)
                    }

                    if device.isBlocked {
                        badge("Blocked", color: .red)
                    } else if device.activeDownloadLimitKBps > 0 || device.activeUploadLimitKBps > 0 {
                        badge("↓ \(NetworkFormatting.formatLimit(kbps: device.activeDownloadLimitKBps))", color: .orange)
                    }

                    if device.known.isRandomizedMAC {
                        badge("Random MAC", color: .purple)
                    }
                }

                HStack(spacing: 8) {
                    if device.isOnline && !device.ipAddress.isEmpty {
                        Text(device.ipAddress)
                    } else {
                        Text("Offline")
                    }
                    Text("•")
                    Text(device.macAddress)
                    if !device.known.deviceModel.isEmpty && device.known.deviceModel != device.displayName {
                        Text("•")
                        Text(device.known.deviceModel)
                    } else if let vendor = device.known.vendorName {
                        Text("•")
                        Text(vendor)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }

            Spacer()

            if device.isOnline {
                HStack(spacing: 14) {
                    Label(NetworkFormatting.formatSpeed(kbps: device.downloadSpeedKBps), systemImage: "arrow.down")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.blue)
                        .frame(width: 96, alignment: .trailing)

                    Label(NetworkFormatting.formatSpeed(kbps: device.uploadSpeedKBps), systemImage: "arrow.up")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.green)
                        .frame(width: 96, alignment: .trailing)
                }
            } else {
                Text("Last seen \(device.known.lastSeenAt.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Menu {
                Button("Edit Device…") {
                    onSelectDevice(device.known)
                }
                Divider()
                Menu("Speed Limit") {
                    Button("Unlimited") {
                        Task { await store.quickSetLimit(device: device.known, downloadKBps: 0, uploadKBps: 0) }
                    }
                    Button("512 KB/s") {
                        Task { await store.quickSetLimit(device: device.known, downloadKBps: 512, uploadKBps: 256) }
                    }
                    Button("1 MB/s") {
                        Task { await store.quickSetLimit(device: device.known, downloadKBps: 1024, uploadKBps: 512) }
                    }
                    Button("2 MB/s") {
                        Task { await store.quickSetLimit(device: device.known, downloadKBps: 2048, uploadKBps: 1024) }
                    }
                    Button("5 MB/s") {
                        Task { await store.quickSetLimit(device: device.known, downloadKBps: 5120, uploadKBps: 2048) }
                    }
                }
                Divider()
                Button(device.isBlocked ? "Unblock Internet Access" : "Block Internet Access", role: device.isBlocked ? nil : .destructive) {
                    Task { await store.quickToggleBlock(device: device.known) }
                }
                Button("Forget Device…", role: .destructive) {
                    devicePendingDelete = device.known
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
            }
            .menuStyle(.borderlessButton)
            .frame(width: 28)
        }
        .padding(.vertical, 5)
    }

    private func deviceIconColor(for device: MergedDevice) -> Color {
        if device.isBlocked { return .red }
        if device.isOnline { return .primary }
        return .secondary
    }

    private func deviceStatusColor(for device: MergedDevice) -> Color {
        if device.isBlocked { return .red }
        if device.isOnline { return .green }
        return .gray
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}
