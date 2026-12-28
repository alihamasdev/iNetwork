import SwiftData
import SwiftUI

private enum PortForwardingSortColumn: String {
    case internalIP
    case internalPort
    case externalPort
    case protocolType
}

enum PortForwardingPresets {
    static let options: [SelectOption<Int>] = [
        SelectOption("21 (FTP)", value: 21),
        SelectOption("23 (TELNET)", value: 23),
        SelectOption("25 (SMTP)", value: 25),
        SelectOption("53 (DNS)", value: 53),
        SelectOption("80 (HTTP)", value: 80),
        SelectOption("3389 (Remote Desktop)", value: 3389),
        SelectOption("9000", value: 9000)
    ]

    static func label(for port: Int) -> String {
        if let match = options.first(where: { $0.value == port }) {
            return match.title
        }
        return "\(port)"
    }
}

struct PortForwardingView: View {
    @Environment(NetworkStore.self) private var store
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    @Binding var searchText: String

    @State private var removingRuleID: String?
    @State private var actionError: String?
    @AppStorage("portForwardingSortColumn") private var sortColumnRaw: String = PortForwardingSortColumn.internalIP.rawValue
    @AppStorage("portForwardingSortDirection") private var sortDirectionRaw: String = SortDirection.ascending.rawValue

    private var sortColumn: PortForwardingSortColumn {
        PortForwardingSortColumn(rawValue: sortColumnRaw) ?? .internalIP
    }

    private var sortDirection: SortDirection {
        SortDirection(rawValue: sortDirectionRaw) ?? .ascending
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
                    CardRow(verticalPadding: 7) {
                        tableHeader
                    }
                    CardDivider()

                    let names = deviceNameByIP
                    ForEach(Array(sortedRules.enumerated()), id: \.element.id) { index, rule in
                        if index > 0 {
                            CardDivider()
                        }
                        CardRow(verticalPadding: 8) {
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
        }
        .onAppear {
            Task {
                await store.refreshPortForwardingNow()
                await store.refreshQosNow()
            }
        }
    }

    private var tableHeader: some View {
        HStack(spacing: 8) {
            SortableColumnHeader(
                title: "Internal IP",
                column: PortForwardingSortColumn.internalIP,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .leading,
                onSelect: applySort
            )
            .frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)

            SortableColumnHeader(
                title: "Internal Port",
                column: PortForwardingSortColumn.internalPort,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 136, alignment: .center)

            SortableColumnHeader(
                title: "External Port",
                column: PortForwardingSortColumn.externalPort,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 120, alignment: .center)

            SortableColumnHeader(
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

    private func applySort(_ column: PortForwardingSortColumn, _ direction: SortDirection) {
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
                CopyableField(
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

    private var deviceIPOptions: [SelectOption<String>] {
        var seenIPs = Set<String>()
        var options: [SelectOption<String>] = []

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
            options.append(SelectOption(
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

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.teal.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                Text("Add Port Forwarding")
                    .font(.title3.weight(.semibold))

                Spacer()
            }
            .padding(18)

            Divider()

            Form {
                Section {
                    SettingsRow("Internal IP") {
                        InternalIPComboSelect(
                            prefix: store.dhcpPool.prefix,
                            deviceOptions: deviceIPOptions,
                            octetText: $hostOctetText,
                            placeholder: "\(store.dhcpPool.startHost)"
                        )
                    }

                    SettingsRow("Internal Port") {
                        ComboSelect(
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

                    SettingsRow("External Port") {
                        ComboSelect(
                            presets: PortForwardingPresets.options,
                            value: $externalPort,
                            placeholder: "1–65535",
                            minValue: 1,
                            maxValue: 65535,
                            maxDigits: 5,
                            displayValueOnly: true
                        )
                    }

                    SettingsRow("Protocol") {
                        DropSelect(
                            "Protocol",
                            options: PortForwardingProtocol.allCases.map { SelectOption($0.displayName, value: $0) },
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
        .frame(width: 480, height: 360)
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

// MARK: - Internal IP Device Picker (Pinned Top Manual + Scrollable 5-Device List)

private struct InternalIPComboSelect: View {
    let prefix: String
    let deviceOptions: [SelectOption<String>]
    @Binding var octetText: String
    var placeholder: String = "100"

    @Environment(\.colorScheme) private var colorScheme
    @State private var isManualMode = false
    @State private var hovering = false
    @State private var isPopoverOpen = false
    @FocusState private var isInputFocused: Bool

    private let maxVisibleDevices = 5
    private let rowHeight: CGFloat = 28

    private var currentFullIP: String {
        let trimmed = octetText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return "\(prefix)\(trimmed)"
    }

    private var matchedDevice: SelectOption<String>? {
        deviceOptions.first { $0.value == currentFullIP }
    }

    var body: some View {
        Group {
            if isManualMode || deviceOptions.isEmpty {
                manualFieldBody
            } else {
                dropdownTriggerBody
            }
        }
        .popover(isPresented: $isPopoverOpen, arrowEdge: .bottom) {
            devicePickerPopover
        }
    }

    private var manualFieldBody: some View {
        HStack(spacing: 0) {
            Text(prefix)
                .font(.system(size: 12.5).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.leading, 8)

            TextField("", text: Binding(
                get: { octetText },
                set: { octetText = String($0.filter(\.isNumber).prefix(3)) }
            ), prompt: Text(placeholder))
            .labelsHidden()
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, weight: .medium).monospacedDigit())
            .frame(width: 34)
            .focused($isInputFocused)
            .focusEffectDisabled()
            .onExitCommand {
                if !deviceOptions.isEmpty {
                    isManualMode = false
                    isInputFocused = false
                }
            }

            if !deviceOptions.isEmpty {
                Button {
                    isPopoverOpen = true
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 4)
                .help("Choose a device")
            } else {
                Spacer().frame(width: 8)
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
                    isInputFocused
                        ? Color.primary.opacity(0.36)
                        : (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.10)),
                    lineWidth: isInputFocused ? 1 : 0.75
                )
        )
        .onTapGesture { isInputFocused = true }
    }

    private var dropdownTriggerBody: some View {
        Button {
            isPopoverOpen = true
        } label: {
            HStack(spacing: 6) {
                if let symbol = matchedDevice?.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Text(matchedDevice?.title ?? (currentFullIP.isEmpty ? "Select Device" : currentFullIP))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(isPopoverOpen ? 0.12 : hovering ? 0.07 : 0))
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private var devicePickerPopover: some View {
        let visibleCount = min(deviceOptions.count, maxVisibleDevices)
        let listHeight = CGFloat(visibleCount) * rowHeight

        return VStack(alignment: .leading, spacing: 0) {
            PickerPopoverRow(
                title: "Manual",
                symbol: "keyboard",
                isSelected: isManualMode || matchedDevice == nil
            ) {
                isPopoverOpen = false
                isManualMode = true
                DispatchQueue.main.async { isInputFocused = true }
            }

            if !deviceOptions.isEmpty {
                Divider()
                    .padding(.vertical, 4)

                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(deviceOptions, id: \.value) { option in
                            PickerPopoverRow(
                                title: option.title,
                                symbol: option.symbol,
                                isSelected: !isManualMode && option.value == currentFullIP
                            ) {
                                isPopoverOpen = false
                                isManualMode = false
                                isInputFocused = false
                                if let last = option.value.split(separator: ".").last {
                                    octetText = String(last)
                                }
                            }
                        }
                    }
                }
                .frame(height: listHeight)
            }
        }
        .padding(6)
        .frame(width: 240)
    }
}

private struct PickerPopoverRow: View {
    let title: String
    let symbol: String?
    let isSelected: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.primary)
                    .opacity(isSelected ? 1 : 0)
                    .frame(width: 12)

                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                }

                Text(title)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 8)
            .frame(height: 27)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(hovering ? 0.10 : 0))
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
