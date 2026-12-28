import SwiftData
import SwiftUI

private enum StaticIPSortColumn: String {
    case device
    case staticIP
    case macAddress
    case status
}

struct StaticIPView: View {
    @Environment(NetworkStore.self) private var store
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    @Binding var searchText: String
    let onSelectDevice: (KnownDevice) -> Void

    @State private var removingMAC: String?
    @State private var actionError: String?
    @AppStorage("staticIPSortColumn") private var sortColumnRaw: String = StaticIPSortColumn.staticIP.rawValue
    @AppStorage("staticIPSortDirection") private var sortDirectionRaw: String = SortDirection.ascending.rawValue

    private var sortColumn: StaticIPSortColumn {
        StaticIPSortColumn(rawValue: sortColumnRaw) ?? .staticIP
    }

    private var sortDirection: SortDirection {
        SortDirection(rawValue: sortDirectionRaw) ?? .ascending
    }

    private var knownByMAC: [String: KnownDevice] {
        Dictionary(uniqueKeysWithValues: knownDevices.map { ($0.macAddress, $0) })
    }

    private var sortedReservations: [StaticIPReservation] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered: [StaticIPReservation]
        if q.isEmpty {
            filtered = store.staticIPReservations
        } else {
            filtered = store.staticIPReservations.filter { res in
                let known = knownByMAC[res.macAddress]
                let name = displayName(for: res, known: known).lowercased()
                let model = known?.deviceModel.lowercased() ?? ""
                return name.contains(q)
                    || model.contains(q)
                    || res.ipAddress.lowercased().contains(q)
                    || res.macAddress.lowercased().contains(q)
                    || res.remark.lowercased().contains(q)
            }
        }

        let asc = (sortDirection == .ascending)
        return filtered.sorted { lhs, rhs in
            let order: ComparisonResult
            switch sortColumn {
            case .device:
                let n0 = displayName(for: lhs, known: knownByMAC[lhs.macAddress])
                let n1 = displayName(for: rhs, known: knownByMAC[rhs.macAddress])
                order = n0.localizedCaseInsensitiveCompare(n1)
            case .staticIP:
                order = lhs.ipAddress.localizedStandardCompare(rhs.ipAddress)
            case .macAddress:
                order = lhs.macAddress.localizedCaseInsensitiveCompare(rhs.macAddress)
            case .status:
                let s0 = statusRank(for: lhs)
                let s1 = statusRank(for: rhs)
                order = s0 == s1 ? .orderedSame : (s0 < s1 ? .orderedAscending : .orderedDescending)
            }

            if order != .orderedSame {
                return asc ? (order == .orderedAscending) : (order == .orderedDescending)
            }
            return lhs.ipAddress.localizedStandardCompare(rhs.ipAddress) == .orderedAscending
        }
    }

    private func displayName(for res: StaticIPReservation, known: KnownDevice?) -> String {
        if let known { return known.displayName }
        if !res.remark.isEmpty { return res.remark }
        return res.macAddress
    }

    private func statusRank(for res: StaticIPReservation) -> Int {
        guard let live = store.liveDevicesByMAC[res.macAddress], !live.isBlocked else { return 2 }
        if !live.ipAddress.isEmpty && live.ipAddress != res.ipAddress { return 1 }
        return 0
    }

    var body: some View {
        PageScrollContainer {
            if let actionError {
                GroupedCard {
                    CardRow(verticalPadding: 8) {
                        HStack(spacing: 7) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.red)
                            Text(actionError)
                                .font(.system(size: 12))
                                .foregroundStyle(.red)
                        }
                    }
                }
            }

            GroupedCard {
                if sortedReservations.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "pin.slash")
                            .font(.system(size: 24, weight: .regular))
                            .foregroundStyle(.tertiary)
                        Text(searchText.isEmpty ? "No static IP reservations" : "No static IP reservations match “\(searchText)”")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220)
                } else {
                    CardRow(verticalPadding: 7) {
                        tableHeader
                    }
                    CardDivider()

                    ForEach(Array(sortedReservations.enumerated()), id: \.element.id) { index, reservation in
                        if index > 0 {
                            CardDivider()
                        }
                        CardRow(verticalPadding: 8) {
                            StaticIPRowView(
                                reservation: reservation,
                                known: knownByMAC[reservation.macAddress],
                                live: store.liveDevicesByMAC[reservation.macAddress],
                                isRemoving: removingMAC == reservation.macAddress,
                                onEdit: {
                                    if let known = knownByMAC[reservation.macAddress] {
                                        onSelectDevice(known)
                                    }
                                },
                                onRemove: {
                                    removeReservation(mac: reservation.macAddress)
                                }
                            )
                        }
                    }
                }
            }
        }
        .onAppear {
            Task {
                await store.refreshStaticIPsNow()
                await store.refreshQosNow()
            }
        }
    }

    private var tableHeader: some View {
        HStack(spacing: 8) {
            SortableColumnHeader(
                title: "Device",
                column: StaticIPSortColumn.device,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .leading,
                onSelect: applySort
            )
            .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)

            SortableColumnHeader(
                title: "Static IP",
                column: StaticIPSortColumn.staticIP,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 126, alignment: .center)

            SortableColumnHeader(
                title: "MAC Address",
                column: StaticIPSortColumn.macAddress,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 154, alignment: .center)

            SortableColumnHeader(
                title: "Status",
                column: StaticIPSortColumn.status,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 108, alignment: .center)

            Color.clear
                .frame(width: 68, height: 1)
        }
    }

    private func applySort(_ column: StaticIPSortColumn, _ direction: SortDirection) {
        sortColumnRaw = column.rawValue
        sortDirectionRaw = direction.rawValue
    }

    private func removeReservation(mac: String) {
        removingMAC = mac
        actionError = nil
        Task {
            do {
                try await store.removeStaticIP(macAddress: mac)
            } catch {
                actionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            removingMAC = nil
        }
    }
}

// MARK: - Add Static IP Modal Sheet

struct AddStaticIPSheet: View {
    @Environment(NetworkStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    @State private var selectedMAC: String = ""
    @State private var hostOctetText: String = ""
    @State private var isSaving = false
    @State private var saveError: String?

    private var knownByMAC: [String: KnownDevice] {
        Dictionary(uniqueKeysWithValues: knownDevices.map { ($0.macAddress, $0) })
    }

    private var availableDevices: [MergedDevice] {
        let merged = store.mergedDevices(from: knownDevices)
        return merged
            .filter { store.staticIPByMAC[$0.macAddress] == nil }
            .sorted { lhs, rhs in
                if lhs.isOnline != rhs.isOnline { return lhs.isOnline }
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }
    }

    private var selectedDevice: MergedDevice? {
        availableDevices.first { $0.macAddress == selectedMAC }
    }

    private var parsedOctet: Int? {
        Int(hostOctetText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var candidateIP: String? {
        guard let octet = parsedOctet else { return nil }
        return store.dhcpPool.fullIP(forHost: octet)
    }

    private var validationError: String? {
        guard !availableDevices.isEmpty else { return nil }
        let trimmed = hostOctetText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let octet = Int(trimmed) else {
            return "Enter a whole number between \(store.dhcpPool.startHost) and \(store.dhcpPool.endHost)."
        }
        if octet < store.dhcpPool.startHost || octet > store.dhcpPool.endHost {
            return "Must be between \(store.dhcpPool.startHost) and \(store.dhcpPool.endHost)."
        }
        let fullIP = store.dhcpPool.fullIP(forHost: octet)
        if fullIP == store.dhcpPool.lanIP {
            return "Cannot use the router's own IP (\(store.dhcpPool.lanIP))."
        }
        if let existing = store.reservationUsingIP(fullIP, excludingMAC: selectedMAC) {
            let owner = knownByMAC[existing.macAddress]?.displayName
                ?? (existing.remark.isEmpty ? existing.macAddress : existing.remark)
            return "\(fullIP) is already reserved for \(owner)."
        }
        return nil
    }

    private var temporaryIPConflict: (ip: String, ownerName: String)? {
        guard validationError == nil,
              let fullIP = candidateIP,
              !selectedMAC.isEmpty,
              let liveConflict = store.onlineDeviceUsingIP(fullIP, excludingMAC: selectedMAC) else {
            return nil
        }
        let owner = knownByMAC[liveConflict.macAddress]?.displayName
            ?? (liveConflict.routerRemark.isEmpty ? liveConflict.routerHostname : liveConflict.routerRemark)
        return (fullIP, owner)
    }

    private var pendingReconnectNote: String? {
        guard validationError == nil,
              let fullIP = candidateIP,
              let device = selectedDevice,
              device.isOnline,
              !device.ipAddress.isEmpty,
              device.ipAddress != fullIP else {
            return nil
        }
        return "Currently \(device.ipAddress). Takes effect when this device reconnects or after a router reboot."
    }

    private var canSave: Bool {
        !isSaving && selectedDevice != nil && parsedOctet != nil && validationError == nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "pin.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.indigo.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                Text("Add Static IP")
                    .font(.title3.weight(.semibold))

                Spacer()
            }
            .padding(18)

            Divider()

            Form {
                if availableDevices.isEmpty {
                    Section {
                        Text(knownDevices.isEmpty
                             ? "No saved devices yet. Connect a device to your Wi-Fi first."
                             : "All saved devices already have a static IP reservation.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        SettingsRow("Device", detail: "Online or previously connected") {
                            DropSelect(
                                "Device",
                                options: availableDevices.map { dev in
                                    SelectOption(
                                        "\(dev.displayName) · \(dev.macAddress)",
                                        value: dev.macAddress,
                                        symbol: dev.known.category.symbolName
                                    )
                                },
                                selection: $selectedMAC
                            )
                        }

                        SettingsRow(
                            "Static IP",
                            detail: "Range: \(store.dhcpPool.startHost) – \(store.dhcpPool.endHost)"
                        ) {
                            StaticIPOctetField(
                                prefix: store.dhcpPool.prefix,
                                octetText: $hostOctetText,
                                placeholder: "\(store.dhcpPool.startHost)",
                                onSubmit: {
                                    if canSave { save() }
                                }
                            )
                        }

                        if let saveError {
                            Label(saveError, systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.red)
                        } else if let validationError {
                            Label(validationError, systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.red)
                        } else if let conflict = temporaryIPConflict {
                            Label(
                                "\(conflict.ip) is currently used by \(conflict.ownerName). Reboot the router or reconnect both devices to avoid an IP conflict.",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                        } else if let pendingReconnectNote {
                            Label(pendingReconnectNote, systemImage: "info.circle")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .font(.system(size: 13))

            Divider()

            HStack {
                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .buttonStyle(.appButton(.secondary))
                .keyboardShortcut(.cancelAction)

                Button {
                    save()
                } label: {
                    if isSaving {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Save")
                    }
                }
                .buttonStyle(.appButton(.primary))
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(14)
        }
        .frame(width: 480, height: 320)
        .onAppear {
            syncDefaultSelection()
        }
        .onChange(of: selectedMAC) { _, newMAC in
            saveError = nil
            prefillOctet(forMAC: newMAC)
        }
    }

    private func syncDefaultSelection() {
        let available = availableDevices
        guard !available.isEmpty else {
            selectedMAC = ""
            hostOctetText = ""
            return
        }
        if !available.contains(where: { $0.macAddress == selectedMAC }) {
            let first = available[0]
            selectedMAC = first.macAddress
            prefillOctet(forMAC: first.macAddress)
        } else if hostOctetText.isEmpty {
            prefillOctet(forMAC: selectedMAC)
        }
    }

    private func prefillOctet(forMAC mac: String) {
        guard !mac.isEmpty else {
            hostOctetText = ""
            return
        }
        let liveIP = store.liveDevicesByMAC[mac]?.ipAddress
        let suggested = store.suggestedHostOctet(forMAC: mac, liveIP: liveIP)
        hostOctetText = "\(suggested)"
    }

    private func save() {
        guard let device = selectedDevice, let fullIP = candidateIP else { return }
        isSaving = true
        saveError = nil
        Task {
            do {
                try await store.setStaticIP(
                    macAddress: device.macAddress,
                    ipAddress: fullIP,
                    remark: device.displayName
                )
                dismiss()
            } catch {
                saveError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isSaving = false
        }
    }
}

// MARK: - Locked Prefix + Last Octet Input

struct StaticIPOctetField: View {
    let prefix: String
    @Binding var octetText: String
    var placeholder: String = "100"
    var onSubmit: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            Text(prefix)
                .font(.system(size: 12.5).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.leading, 8)

            TextField("", text: Binding(
                get: { octetText },
                set: { newValue in
                    let digitsOnly = newValue.filter(\.isNumber)
                    octetText = String(digitsOnly.prefix(3))
                }
            ), prompt: Text(placeholder))
            .labelsHidden()
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, weight: .medium).monospacedDigit())
            .frame(width: 34)
            .padding(.trailing, 8)
            .focused($isFocused)
            .focusEffectDisabled()
            .onSubmit {
                onSubmit?()
            }
        }
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(
                    isFocused
                        ? Color.primary.opacity(0.36)
                        : (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.10)),
                    lineWidth: isFocused ? 1 : 0.75
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .onTapGesture { isFocused = true }
    }
}

// MARK: - Reserved Row

private struct StaticIPRowView: View {
    let reservation: StaticIPReservation
    let known: KnownDevice?
    let live: LiveDevice?
    let isRemoving: Bool
    let onEdit: () -> Void
    let onRemove: () -> Void

    private var isOnline: Bool {
        live != nil && !(live?.isBlocked ?? false)
    }

    private var isPending: Bool {
        guard isOnline, let liveIP = live?.ipAddress, !liveIP.isEmpty else { return false }
        return liveIP != reservation.ipAddress
    }

    private var displayName: String {
        if let known { return known.displayName }
        if !reservation.remark.isEmpty { return reservation.remark }
        return reservation.macAddress
    }

    private var isBlocked: Bool {
        (live?.isBlocked ?? false) || (known?.isBlocked ?? false)
    }

    private var isThisMac: Bool {
        live?.isThisMac ?? false
    }

    private var iconColor: Color {
        if isBlocked { return .red }
        if isThisMac { return .blue }
        if isOnline { return .primary }
        return .secondary
    }

    private var statusDotColor: Color? {
        if isBlocked { return .red }
        if isOnline { return .green }
        return nil
    }

    var body: some View {
        HStack(spacing: 8) {
            // Column 1: Device
            Button(action: onEdit) {
                HStack(spacing: 10) {
                    ZStack(alignment: .bottomTrailing) {
                        Image(systemName: known?.category.symbolName ?? "network")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(iconColor)
                            .frame(width: 34, height: 34)
                            .background(
                                isThisMac ? Color.blue.opacity(0.16) : Color.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )

                        if let dotColor = statusDotColor {
                            Circle()
                                .fill(dotColor)
                                .frame(width: 8, height: 8)
                                .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                        }
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayName)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if let model = known?.deviceModel, !model.isEmpty {
                            Text(model)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(minWidth: 96, maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(known == nil)
            .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)

            // Column 2: Static IP
            CopyableField(
                text: reservation.ipAddress,
                isCopyable: true,
                font: .system(size: 12).monospacedDigit(),
                alignment: .center
            )
            .frame(width: 126, alignment: .center)

            // Column 3: MAC Address
            CopyableField(
                text: reservation.macAddress,
                isCopyable: true,
                font: .system(size: 11.5).monospacedDigit(),
                alignment: .center
            )
            .frame(width: 154, alignment: .center)

            // Column 4: Status
            statusView
                .frame(width: 108, alignment: .center)

            // Column 5: Remove
            Button(action: onRemove) {
                if isRemoving {
                    ProgressView().controlSize(.small)
                } else {
                    Text("Remove")
                }
            }
            .buttonStyle(.appButton(.secondary, size: .small, tint: AppButtonStyle.dangerTint))
            .disabled(isRemoving)
            .frame(width: 68, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var statusView: some View {
        if isPending, let liveIP = live?.ipAddress {
            Text("Pending")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.orange)
                .help("Currently \(liveIP). Switches to \(reservation.ipAddress) when this device reconnects or the router reboots.")
        } else if isOnline {
            Text("Active")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.green)
        } else {
            Text("Offline")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Shared IP Address Cell with Leading Pin Inside Hover Pill

struct DeviceIPAddressCell: View {
    let liveIP: String
    let isOnline: Bool
    let staticReservation: StaticIPReservation?

    var body: some View {
        if isOnline {
            if let res = staticReservation, liveIP != "—" && res.ipAddress != liveIP {
                CopyableField(
                    text: liveIP,
                    isCopyable: true,
                    font: .system(size: 12).monospacedDigit(),
                    alignment: .center,
                    leadingSymbol: "pin.fill",
                    leadingSymbolColor: .orange,
                    customHelp: "Pending static IP \(res.ipAddress). Click to copy \(liveIP)."
                )
            } else if let res = staticReservation, res.ipAddress == liveIP {
                CopyableField(
                    text: liveIP,
                    isCopyable: true,
                    font: .system(size: 12).monospacedDigit(),
                    alignment: .center,
                    leadingSymbol: "pin.fill",
                    leadingSymbolColor: .indigo,
                    customHelp: "Static IP. Click to copy."
                )
            } else {
                CopyableField(
                    text: liveIP,
                    isCopyable: liveIP != "—",
                    font: .system(size: 12).monospacedDigit(),
                    alignment: .center
                )
            }
        } else if let res = staticReservation {
            CopyableField(
                text: res.ipAddress,
                isCopyable: true,
                font: .system(size: 12).monospacedDigit(),
                alignment: .center,
                leadingSymbol: "pin.fill",
                leadingSymbolColor: .secondary,
                customHelp: "Reserved static IP (offline). Click to copy."
            )
        } else {
            CopyableField(
                text: "—",
                isCopyable: false,
                font: .system(size: 12).monospacedDigit(),
                alignment: .center
            )
        }
    }
}
