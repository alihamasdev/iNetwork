import SwiftData
import SwiftUI

enum PortForwardingPresets {
    static let options: [UI.SelectOption<Int>] = [
        UI.SelectOption("21 (FTP)", value: 21),
        UI.SelectOption("23 (TELNET)", value: 23),
        UI.SelectOption("25 (SMTP)", value: 25),
        UI.SelectOption("53 (DNS)", value: 53),
        UI.SelectOption("80 (HTTP)", value: 80),
        UI.SelectOption("3389 (Remote Desktop)", value: 3389),
        UI.SelectOption("9000", value: 9000)
    ]

    static func label(for port: Int) -> String {
        if let match = options.first(where: { $0.value == port }) {
            return match.title
        }
        return "\(port)"
    }
}

private enum PortForwardingSortColumn: String {
    case internalIP
    case internalPort
    case externalPort
    case protocolType
}

struct PortForwardingView: View {
    @Environment(NetworkStore.self) private var store
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    @Binding var searchText: String

    @State private var removingRuleID: String?
    @State private var actionError: String?
    @AppStorage("portForwardingSortColumn") private var sortColumnRaw: String = PortForwardingSortColumn.internalIP.rawValue
    @AppStorage("portForwardingSortDirection") private var sortDirectionRaw: String = UI.SortDirection.ascending.rawValue

    private var sortColumn: PortForwardingSortColumn {
        PortForwardingSortColumn(rawValue: sortColumnRaw) ?? .internalIP
    }

    private var sortDirection: UI.SortDirection {
        UI.SortDirection(rawValue: sortDirectionRaw) ?? .ascending
    }

    private var deviceNameByIP: [String: String] {
        var map: [String: String] = [:]
        for res in store.staticIPReservations {
            if let known = knownDevices.first(where: { $0.macAddress == res.macAddress }) {
                map[res.ipAddress] = known.displayName
            } else if !res.remark.isEmpty {
                map[res.ipAddress] = res.remark
            }
        }
        for live in store.liveDevicesByMAC.values where !live.ipAddress.isEmpty {
            if let known = knownDevices.first(where: { $0.macAddress == live.macAddress }) {
                map[live.ipAddress] = known.displayName
            } else if !live.routerRemark.isEmpty {
                map[live.ipAddress] = live.routerRemark
            } else if !live.routerHostname.isEmpty && live.routerHostname != "Unknown" {
                map[live.ipAddress] = live.routerHostname
            }
        }
        return map
    }

    private var sortedRules: [PortForwardingRule] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let names = deviceNameByIP
        let filtered: [PortForwardingRule]
        if q.isEmpty {
            filtered = store.portForwardingRules
        } else {
            filtered = store.portForwardingRules.filter { rule in
                let deviceName = names[rule.internalIP]?.lowercased() ?? ""
                return rule.internalIP.lowercased().contains(q)
                    || "\(rule.internalPort)".contains(q)
                    || "\(rule.externalPort)".contains(q)
                    || rule.protocolType.displayName.lowercased().contains(q)
                    || deviceName.contains(q)
            }
        }

        let asc = (sortDirection == .ascending)
        return filtered.sorted { lhs, rhs in
            let order: ComparisonResult
            switch sortColumn {
            case .internalIP:
                order = lhs.internalIP.localizedStandardCompare(rhs.internalIP)
            case .internalPort:
                order = lhs.internalPort == rhs.internalPort
                    ? .orderedSame
                    : (lhs.internalPort < rhs.internalPort ? .orderedAscending : .orderedDescending)
            case .externalPort:
                order = lhs.externalPort == rhs.externalPort
                    ? .orderedSame
                    : (lhs.externalPort < rhs.externalPort ? .orderedAscending : .orderedDescending)
            case .protocolType:
                order = lhs.protocolType.displayName.localizedCaseInsensitiveCompare(rhs.protocolType.displayName)
            }

            if order != .orderedSame {
                return asc ? (order == .orderedAscending) : (order == .orderedDescending)
            }
            return lhs.externalPort < rhs.externalPort
        }
    }

    var body: some View {
        Form {
            if let actionError {
                Section {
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

            Section {
                if sortedRules.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 24, weight: .regular))
                            .foregroundStyle(.tertiary)
                        Text(searchText.isEmpty ? "No port forwarding rules" : "No port forwarding rules match “\(searchText)”")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220)
                } else {
                    tableHeader

                    let names = deviceNameByIP
                    ForEach(sortedRules) { rule in
                        PortForwardingRowView(
                            rule: rule,
                            deviceName: names[rule.internalIP],
                            isRemoving: removingRuleID == rule.id,
                            onRemove: { removeRule(rule) }
                        )
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            Task {
                await store.refreshPortForwardingNow()
                await store.refreshQosNow()
            }
        }
    }

    private var tableHeader: some View {
        HStack(spacing: 8) {
            UI.SortableColumnHeader(
                title: "Internal IP",
                column: PortForwardingSortColumn.internalIP,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .leading,
                onSelect: applySort
            )
            .frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)

            UI.SortableColumnHeader(
                title: "Internal Port",
                column: PortForwardingSortColumn.internalPort,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 136, alignment: .center)

            UI.SortableColumnHeader(
                title: "External Port",
                column: PortForwardingSortColumn.externalPort,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 120, alignment: .center)

            UI.SortableColumnHeader(
                title: "Protocol",
                column: PortForwardingSortColumn.protocolType,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 100, alignment: .center)

            Color.clear
                .frame(width: 68, height: 1)
        }
    }

    private func applySort(_ column: PortForwardingSortColumn, _ direction: UI.SortDirection) {
        sortColumnRaw = column.rawValue
        sortDirectionRaw = direction.rawValue
    }

    private func removeRule(_ rule: PortForwardingRule) {
        removingRuleID = rule.id
        actionError = nil
        Task {
            do {
                try await store.removePortForwardingRule(rule)
            } catch {
                actionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            removingRuleID = nil
        }
    }
}

// MARK: - Port Forwarding Row

private struct PortForwardingRowView: View {
    let rule: PortForwardingRule
    let deviceName: String?
    let isRemoving: Bool
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // Column 1: Internal IP (+ matched device name if known)
            VStack(alignment: .leading, spacing: 2) {
                UI.CopyableField(
                    text: rule.internalIP,
                    isCopyable: true,
                    font: .system(size: 12.5, weight: .medium).monospacedDigit(),
                    alignment: .leading
                )
                if let deviceName, !deviceName.isEmpty {
                    Text(deviceName)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 7)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)

            // Column 2: Internal Port
            Text("\(rule.internalPort)")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .frame(width: 136, alignment: .center)

            // Column 3: External Port
            Text("\(rule.externalPort)")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .frame(width: 120, alignment: .center)

            // Column 4: Protocol
            Text(rule.protocolType.displayName)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(width: 100, alignment: .center)

            // Column 5: Remove
            UI.Button(
                "Remove",
                variant: .destructive,
                size: .small,
                isBusy: isRemoving,
                isDisabled: isRemoving,
                action: onRemove
            )
            .frame(width: 68, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Add Port Forwarding Modal Sheet

struct AddPortForwardingSheet: View {
    @Environment(NetworkStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    @State private var hostOctetText: String = ""
    @State private var internalPort: Int = 21
    @State private var externalPort: Int = 21
    @State private var protocolType: PortForwardingProtocol = .both
    @State private var isSaving = false
    @State private var saveError: String?

    private var deviceIPOptions: [UI.SelectOption<String>] {
        var seenIPs = Set<String>()
        var options: [UI.SelectOption<String>] = []

        let merged = store.mergedDevices(from: knownDevices).sorted { lhs, rhs in
            if lhs.isThisMac != rhs.isThisMac { return lhs.isThisMac }
            if lhs.isOnline != rhs.isOnline { return lhs.isOnline }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }

        for dev in merged {
            let ip: String?
            if dev.isOnline && !dev.ipAddress.isEmpty {
                ip = dev.ipAddress
            } else if let reserved = store.staticIPByMAC[dev.macAddress]?.ipAddress {
                ip = reserved
            } else {
                ip = nil
            }
            guard let ip, ip.hasPrefix(store.dhcpPool.prefix), !seenIPs.contains(ip) else { continue }
            seenIPs.insert(ip)
            options.append(UI.SelectOption(
                "\(dev.displayName) · \(ip)",
                value: ip,
                symbol: dev.known.category.symbolName
            ))
        }
        return options
    }

    private var parsedOctet: Int? {
        Int(hostOctetText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var candidateIP: String? {
        guard let octet = parsedOctet else { return nil }
        return store.dhcpPool.fullIP(forHost: octet)
    }

    private var validationError: String? {
        let trimmed = hostOctetText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let octet = Int(trimmed), octet >= 1 && octet <= 254 else {
            return "Enter a valid host number between 1 and 254."
        }
        let fullIP = store.dhcpPool.fullIP(forHost: octet)
        if fullIP == store.dhcpPool.lanIP {
            return "Internal IP cannot be the router's own address (\(store.dhcpPool.lanIP))."
        }
        if !(1...65535).contains(internalPort) {
            return "Internal port must be between 1 and 65535."
        }
        if !(1...65535).contains(externalPort) {
            return "External port must be between 1 and 65535."
        }
        if store.portForwardingRules.contains(where: { $0.externalPort == externalPort }) {
            return "External port \(externalPort) is already forwarded."
        }
        return nil
    }

    private var canSave: Bool {
        !isSaving && parsedOctet != nil && validationError == nil
    }

    private var hasStatusBanner: Bool {
        saveError != nil || validationError != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(Color.teal.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Text("Add Port Forwarding")
                            .font(.system(size: 22, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowSeparator(.hidden)

                    UI.SettingsRow("Internal IP") {
                        UI.PrefixedManualSelect(
                            prefix: store.dhcpPool.prefix,
                            options: deviceIPOptions,
                            suffixText: $hostOctetText,
                            placeholder: "\(store.dhcpPool.startHost)"
                        )
                    }

                    UI.SettingsRow("Internal Port") {
                        UI.ManualSelect(
                            presets: PortForwardingPresets.options,
                            value: $internalPort,
                            placeholder: "1–65535",
                            minValue: 1,
                            maxValue: 65535,
                            maxDigits: 5,
                            displayValueOnly: true,
                            onPresetSelected: { picked in
                                externalPort = picked
                            },
                            onCommitManual: { picked in
                                externalPort = picked
                            }
                        )
                    }

                    UI.SettingsRow("External Port") {
                        UI.ManualSelect(
                            presets: PortForwardingPresets.options,
                            value: $externalPort,
                            placeholder: "1–65535",
                            minValue: 1,
                            maxValue: 65535,
                            maxDigits: 5,
                            displayValueOnly: true
                        )
                    }

                    UI.SettingsRow("Protocol") {
                        UI.Select(
                            "Protocol",
                            options: PortForwardingProtocol.allCases.map { UI.SelectOption($0.displayName, value: $0) },
                            selection: $protocolType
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
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .font(.system(size: 13))

            Divider()

            HStack {
                Spacer()

                UI.Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                UI.Button(
                    "Save",
                    variant: .prominent,
                    isBusy: isSaving,
                    isDisabled: !canSave
                ) {
                    save()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 480, height: hasStatusBanner ? 460 : 418)
        .onAppear {
            if hostOctetText.isEmpty, let first = deviceIPOptions.first,
               let last = first.value.split(separator: ".").last {
                hostOctetText = String(last)
            }
        }
    }

    private func save() {
        guard let fullIP = candidateIP else { return }
        isSaving = true
        saveError = nil
        Task {
            do {
                try await store.addPortForwardingRule(
                    internalIP: fullIP,
                    internalPort: internalPort,
                    externalPort: externalPort,
                    protocolType: protocolType
                )
                dismiss()
            } catch {
                saveError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isSaving = false
        }
    }
}
