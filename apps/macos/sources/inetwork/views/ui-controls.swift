import AppKit
import SwiftUI

/// Namespace for all custom reusable iNetwork UI components (`UI.Button`, `UI.Input`, `UI.Select`, etc.).
enum UI {

    // MARK: - Shared Surface Variant & Control Size

    enum SurfaceVariant {
        /// Always shows the Liquid Glass capsule background (default).
        case glass
        /// Transparent at rest; reveals the Liquid Glass capsule background on hover or focus.
        case ghost
    }

    enum Size {
        case small
        case regular
    }

    // MARK: - UI.Button (Liquid Glass on macOS 26+, Native Fallback on macOS 15)

    struct Button<Label: View>: View {
        enum Variant {
            /// Standard Liquid Glass button (`.glass` on macOS 26+, `.bordered` on macOS 15).
            case glass
            /// Prominent tinted Liquid Glass button (`.glassProminent` on macOS 26+, `.borderedProminent` on macOS 15).
            case prominent
            /// Destructive Liquid Glass button (translucent red-tinted glass on macOS 26+, soft red capsule on macOS 15).
            case destructive
            /// Transparent at rest; shows Liquid Glass capsule background on hover.
            case ghost
        }

        static var dangerTint: Color { Color(red: 1.0, green: 0.37, blue: 0.34) }

        let variant: Variant
        let size: UI.Size
        let isBusy: Bool
        let isDisabled: Bool
        let minWidth: CGFloat?
        let action: () -> Void
        private let label: Label

        @State private var isHovering = false
        @AppStorage("useLiquidGlassControls") private var useLiquidGlassControls = true

        init(
            variant: Variant = .glass,
            size: UI.Size = .regular,
            isBusy: Bool = false,
            isDisabled: Bool = false,
            minWidth: CGFloat? = nil,
            action: @escaping () -> Void,
            @ViewBuilder label: () -> Label
        ) {
            self.variant = variant
            self.size = size
            self.isBusy = isBusy
            self.isDisabled = isDisabled
            self.minWidth = minWidth
            self.action = action
            self.label = label()
        }

        @ViewBuilder
        private var buttonContent: some View {
            ZStack {
                label
                    .opacity(isBusy ? 0 : 1)
                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .frame(minWidth: minWidth)
        }

        var body: some View {
            if variant == .ghost {
                let height: CGFloat = (size == .small) ? 22 : 28
                let horizontalPadding: CGFloat = (size == .small) ? 8 : 12

                SwiftUI.Button(action: action) {
                    buttonContent
                        .font(.system(size: size == .small ? 12 : 13))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, horizontalPadding)
                        .frame(height: height)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)
                .opacity(isDisabled ? 0.45 : 1)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.14)) {
                        isHovering = hovering
                    }
                }
                .glassCapsuleSurface(.ghost, isHovering: isHovering && !isDisabled)
            } else if useLiquidGlassControls, #available(macOS 26.0, *) {
                let glassControlSize: ControlSize = (size == .small) ? .small : .large
                switch variant {
                case .glass, .ghost:
                    SwiftUI.Button(action: action) {
                        buttonContent
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(glassControlSize)
                    .disabled(isDisabled)
                case .prominent:
                    SwiftUI.Button(action: action) {
                        buttonContent
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(glassControlSize)
                    .disabled(isDisabled)
                case .destructive:
                    let height: CGFloat = (size == .small) ? 22 : 28
                    let horizontalPadding: CGFloat = (size == .small) ? 9 : 14

                    SwiftUI.Button(action: action) {
                        buttonContent
                            .font(.system(size: size == .small ? 11.5 : 13, weight: .medium))
                            .foregroundStyle(Self.dangerTint)
                            .padding(.horizontal, horizontalPadding)
                            .frame(height: height)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(Color.red.opacity(0.26)).interactive(), in: .capsule)
                    .disabled(isDisabled)
                    .opacity(isDisabled ? 0.45 : 1)
                }
            } else {
                let legacyControlSize: ControlSize = (size == .small) ? .small : .regular
                switch variant {
                case .glass, .ghost:
                    SwiftUI.Button(action: action) {
                        buttonContent
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(legacyControlSize)
                    .disabled(isDisabled)
                case .prominent:
                    SwiftUI.Button(action: action) {
                        buttonContent
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(legacyControlSize)
                    .disabled(isDisabled)
                case .destructive:
                    let height: CGFloat = (size == .small) ? 22 : 26
                    let horizontalPadding: CGFloat = (size == .small) ? 9 : 12

                    SwiftUI.Button(action: action) {
                        buttonContent
                            .font(.system(size: size == .small ? 11.5 : 13, weight: .medium))
                            .foregroundStyle(Self.dangerTint)
                            .padding(.horizontal, horizontalPadding)
                            .frame(height: height)
                            .background(Color.red.opacity(0.18), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isDisabled)
                    .opacity(isDisabled ? 0.45 : 1)
                }
            }
        }
    }

    // MARK: - UI.SettingsRow

    struct SettingsRow<Trailing: View>: View {
        let title: String
        var detail: String = ""
        @ViewBuilder let trailing: () -> Trailing

        init(_ title: String, detail: String = "", @ViewBuilder trailing: @escaping () -> Trailing) {
            self.title = title
            self.detail = detail
            self.trailing = trailing
        }

        var body: some View {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13))
                        .foregroundStyle(.primary)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                trailing()
            }
        }
    }

    // MARK: - UI.SelectOption

    struct SelectOption<Value: Hashable> {
        let title: String
        let value: Value
        let symbol: String?

        init(_ title: String, value: Value, symbol: String? = nil) {
            self.title = title
            self.value = value
            self.symbol = symbol
        }
    }

    // MARK: - UI.Select (Predefined Options Select)

    struct Select<Option: Hashable>: View {
        let title: String
        let options: [UI.SelectOption<Option>]
        @Binding var selection: Option
        var variant: UI.SurfaceVariant = .glass
        var size: UI.Size = .regular

        @State private var isHovering = false

        init(
            _ title: String,
            options: [UI.SelectOption<Option>],
            selection: Binding<Option>,
            variant: UI.SurfaceVariant = .glass,
            size: UI.Size = .regular
        ) {
            self.title = title
            self.options = options
            self._selection = selection
            self.variant = variant
            self.size = size
        }

        init(
            _ title: String,
            options: [(title: String, value: Option)],
            selection: Binding<Option>,
            variant: UI.SurfaceVariant = .glass,
            size: UI.Size = .regular
        ) {
            self.title = title
            self.options = options.map { UI.SelectOption($0.title, value: $0.value) }
            self._selection = selection
            self.variant = variant
            self.size = size
        }

        private var selectedOption: UI.SelectOption<Option>? {
            options.first { $0.value == selection }
        }

        var body: some View {
            let height: CGFloat = (size == .small) ? 24 : 28
            let horizontalPadding: CGFloat = (size == .small) ? 9 : 12
            let fontSize: CGFloat = (size == .small) ? 12 : 13

            Menu {
                Picker("", selection: $selection) {
                    ForEach(options, id: \.value) { option in
                        if let symbol = option.symbol {
                            Label(option.title, systemImage: symbol)
                                .tag(option.value)
                        } else {
                            Text(option.title)
                                .tag(option.value)
                        }
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 6) {
                    if let symbol = selectedOption?.symbol {
                        Image(systemName: symbol)
                            .font(.system(size: fontSize - 1, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(selectedOption?.title ?? title)
                        .font(.system(size: fontSize))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: size == .small ? 9 : 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, horizontalPadding)
                .frame(height: height)
                .contentShape(Capsule())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel(title)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.14)) {
                    isHovering = hovering
                }
            }
            .glassCapsuleSurface(variant, isHovering: isHovering)
        }
    }

    // MARK: - UI.ManualSelect (Preset Select + Manual Numeric Input)

    struct ManualSelect: View {
        let presets: [UI.SelectOption<Int>]
        @Binding var value: Int
        var variant: UI.SurfaceVariant = .glass
        var size: UI.Size = .regular
        var placeholder: String = ""
        var suffix: String? = nil
        var minValue: Int = 1
        var maxValue: Int = 65535
        var maxDigits: Int = 5
        var displayValueOnly: Bool = false
        var dimmedWhenUnset: Bool = false
        var onPresetSelected: ((Int) -> Void)? = nil
        var onCommitManual: ((Int) -> Void)? = nil

        @State private var isHovering = false
        @State private var isManualMode = false
        @State private var manualText = ""
        @FocusState private var isInputFocused: Bool

        private var matchingPreset: UI.SelectOption<Int>? {
            presets.first { $0.value == value }
        }

        private var displayTitle: String {
            if !displayValueOnly, let match = matchingPreset {
                return match.title
            }
            if value > 0 {
                if let suffix {
                    return "\(value) \(suffix)"
                }
                return "\(value)"
            }
            return matchingPreset?.title ?? (placeholder.isEmpty ? "Select" : placeholder)
        }

        var body: some View {
            Group {
                if isManualMode {
                    manualInputBody
                } else {
                    dropdownBody
                }
            }
            .onChange(of: value) { _, newValue in
                if isManualMode && !isInputFocused {
                    manualText = newValue > 0 ? "\(newValue)" : ""
                }
            }
        }

        private var dropdownBody: some View {
            let height: CGFloat = (size == .small) ? 24 : 28
            let horizontalPadding: CGFloat = (size == .small) ? 9 : 12
            let fontSize: CGFloat = (size == .small) ? 12 : 13

            return Menu {
                Picker("", selection: Binding(
                    get: { value },
                    set: { picked in
                        isManualMode = false
                        isInputFocused = false
                        value = picked
                        onPresetSelected?(picked)
                    }
                )) {
                    ForEach(presets, id: \.value) { option in
                        Text(displayValueOnly ? "\(option.value)" : option.title)
                            .tag(option.value)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()

                Divider()

                SwiftUI.Button("Manual…") {
                    enterManualMode()
                }
            } label: {
                HStack(spacing: 5) {
                    Text(displayTitle)
                        .font(.system(size: fontSize).monospacedDigit())
                        .foregroundStyle(dimmedWhenUnset ? .secondary : .primary)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: size == .small ? 8.5 : 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, horizontalPadding)
                .frame(height: height)
                .contentShape(Capsule())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.14)) {
                    isHovering = hovering
                }
            }
            .glassCapsuleSurface(variant, isHovering: isHovering)
        }

        private var manualInputBody: some View {
            let height: CGFloat = (size == .small) ? 24 : 28
            let horizontalPadding: CGFloat = (size == .small) ? 9 : 12
            let fontSize: CGFloat = (size == .small) ? 12 : 13

            return HStack(spacing: 5) {
                TextField("", text: Binding(
                    get: { manualText },
                    set: { newValue in
                        let digitsOnly = String(newValue.filter(\.isNumber).prefix(maxDigits))
                        manualText = digitsOnly
                        if let parsed = Int(digitsOnly), parsed >= minValue && parsed <= maxValue {
                            value = parsed
                            onCommitManual?(parsed)
                        }
                    }
                ), prompt: Text(placeholder.isEmpty ? "\(minValue)–\(maxValue)" : placeholder))
                .labelsHidden()
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .font(.system(size: fontSize).monospacedDigit())
                .frame(width: size == .small ? 48 : 64)
                .focused($isInputFocused)
                .onSubmit { commitManual() }
                .onExitCommand { exitManual() }

                if let suffix {
                    Text(suffix)
                        .font(.system(size: size == .small ? 10.5 : 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }

                SwiftUI.Button {
                    commitManual()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Apply value")
            }
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .glassCapsuleSurface(variant, isHovering: true, isActive: true)
            .onChange(of: isInputFocused) { _, focused in
                if !focused && isManualMode {
                    commitManual()
                }
            }
        }

        private func enterManualMode() {
            manualText = value > 0 ? "\(value)" : ""
            isHovering = false
            isManualMode = true
            Task {
                isInputFocused = true
            }
        }

        private func commitManual() {
            let trimmed = manualText.trimmingCharacters(in: .whitespacesAndNewlines)
            if let parsed = Int(trimmed), parsed >= minValue && parsed <= maxValue {
                value = parsed
                onCommitManual?(parsed)
            }
            isManualMode = false
            isInputFocused = false
        }

        private func exitManual() {
            isManualMode = false
            isInputFocused = false
        }
    }

    // MARK: - UI.PrefixedManualSelect (Preset Select + Prefixed Manual Input)

    struct PrefixedManualSelect: View {
        let prefix: String
        let options: [UI.SelectOption<String>]
        @Binding var suffixText: String
        var placeholder: String = "100"
        var maxDigits: Int = 3
        var variant: UI.SurfaceVariant = .glass

        @State private var isHovering = false
        @State private var isManualMode = false
        @FocusState private var isInputFocused: Bool

        private var currentFullValue: String {
            let trimmed = suffixText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return "" }
            return "\(prefix)\(trimmed)"
        }

        private var matchedOption: UI.SelectOption<String>? {
            options.first { $0.value == currentFullValue }
        }

        var body: some View {
            if isManualMode || options.isEmpty {
                manualFieldBody
            } else {
                dropdownBody
            }
        }

        private var dropdownBody: some View {
            Menu {
                SwiftUI.Button("Manual…") {
                    isHovering = false
                    isManualMode = true
                    Task {
                        isInputFocused = true
                    }
                }

                Divider()

                Picker("", selection: Binding(
                    get: { currentFullValue },
                    set: { picked in
                        isManualMode = false
                        isInputFocused = false
                        if let last = picked.split(separator: ".").last {
                            suffixText = String(last)
                        }
                    }
                )) {
                    ForEach(options, id: \.value) { option in
                        if let symbol = option.symbol {
                            Label(option.title, systemImage: symbol)
                                .tag(option.value)
                        } else {
                            Text(option.title)
                                .tag(option.value)
                        }
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 6) {
                    if let symbol = matchedOption?.symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(matchedOption?.title ?? (currentFullValue.isEmpty ? "\(prefix)\(placeholder)" : currentFullValue))
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .frame(height: 28)
                .contentShape(Capsule())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.14)) {
                    isHovering = hovering
                }
            }
            .glassCapsuleSurface(variant, isHovering: isHovering)
        }

        private var manualFieldBody: some View {
            HStack(spacing: 0) {
                Text(prefix)
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(.secondary)

                TextField("", text: Binding(
                    get: { suffixText },
                    set: { suffixText = String($0.filter(\.isNumber).prefix(maxDigits)) }
                ), prompt: Text(placeholder))
                .labelsHidden()
                .textFieldStyle(.plain)
                .multilineTextAlignment(.leading)
                .font(.system(size: 13).monospacedDigit())
                .frame(width: 34)
                .focused($isInputFocused)
                .onExitCommand {
                    if !options.isEmpty {
                        isManualMode = false
                        isInputFocused = false
                    }
                }

                if !options.isEmpty {
                    Rectangle()
                        .fill(Color.primary.opacity(0.16))
                        .frame(width: 1, height: 14)
                        .padding(.horizontal, 6)

                    Menu {
                        Picker("", selection: Binding(
                            get: { currentFullValue },
                            set: { picked in
                                isManualMode = false
                                isInputFocused = false
                                if let last = picked.split(separator: ".").last {
                                    suffixText = String(last)
                                }
                            }
                        )) {
                            ForEach(options, id: \.value) { option in
                                if let symbol = option.symbol {
                                    Label(option.title, systemImage: symbol)
                                        .tag(option.value)
                                } else {
                                    Text(option.title)
                                        .tag(option.value)
                                }
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } label: {
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 16, height: 16)
                    }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(.plain)
                    .help("Choose a device")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
            .glassCapsuleSurface(variant, isHovering: true, isActive: true)
        }
    }

    // MARK: - UI.BandwidthLimitSelect

    struct BandwidthLimitSelect: View {
        let activeLimitKBps: Int
        let presetsKBps: [Int]
        let unit: SpeedUnit
        var variant: UI.SurfaceVariant = .glass
        var size: UI.Size = .small
        var dimWhenUnlimited: Bool = true
        let onSelectLimit: (Int) -> Void

        private var options: [UI.SelectOption<Int>] {
            var values = [0] + presetsKBps.filter { $0 > 0 && $0 < AppConfig.tendaUnlimitedKBps }
            if activeLimitKBps > 0 && activeLimitKBps < AppConfig.tendaUnlimitedKBps && !values.contains(activeLimitKBps) {
                values.append(activeLimitKBps)
            }
            let sorted = Array(Set(values)).sorted()
            return sorted.map { UI.SelectOption(NetworkFormatting.formatLimit(kbps: $0, unit: unit), value: $0) }
        }

        private var isLimited: Bool {
            activeLimitKBps > 0 && activeLimitKBps < AppConfig.tendaUnlimitedKBps
        }

        var body: some View {
            UI.ManualSelect(
                presets: options,
                value: Binding(
                    get: { isLimited ? activeLimitKBps : 0 },
                    set: { picked in
                        if picked != (isLimited ? activeLimitKBps : 0) {
                            onSelectLimit(picked)
                        }
                    }
                ),
                variant: variant,
                size: size,
                placeholder: "KB/s",
                suffix: "KB/s",
                minValue: 1,
                maxValue: AppConfig.tendaUnlimitedKBps - 1,
                maxDigits: 5,
                dimmedWhenUnset: dimWhenUnlimited && !isLimited
            )
        }
    }

    // MARK: - UI.SortDirection & UI.SortableColumnHeader

    enum SortDirection: String, CaseIterable, Sendable {
        case ascending = "Ascending Order"
        case descending = "Descending Order"

        var chevronSymbol: String {
            switch self {
            case .ascending: "chevron.up"
            case .descending: "chevron.down"
            }
        }
    }

    struct SortableColumnHeader<Column: Hashable>: View {
        let title: String
        let column: Column
        let activeColumn: Column
        let direction: UI.SortDirection
        var alignment: Alignment = .center
        let onSelect: (Column, UI.SortDirection) -> Void

        @State private var hovering = false

        private var isActive: Bool {
            activeColumn == column
        }

        var body: some View {
            Menu {
                Picker("", selection: Binding<UI.SortDirection?>(
                    get: { isActive ? direction : nil },
                    set: { picked in
                        if let picked {
                            onSelect(column, picked)
                        }
                    }
                )) {
                    ForEach(UI.SortDirection.allCases, id: \.self) { option in
                        Text(option.rawValue)
                            .tag(Optional(option))
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 4) {
                    Text(title)
                        .lineLimit(1)

                    if isActive {
                        Image(systemName: direction.chevronSymbol)
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.primary.opacity(hovering ? 0.06 : 0))
                )
                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: alignment)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .help("Click to sort by \(title)")
        }
    }

    // MARK: - UI.CopyableField

    struct CopyableField: View {
        let text: String
        var isCopyable: Bool = true
        var font: Font = .system(size: 12).monospacedDigit()
        var alignment: Alignment = .leading
        var leadingSymbol: String? = nil
        var leadingSymbolColor: Color = .secondary
        var customHelp: String? = nil

        var body: some View {
            HStack(spacing: 5) {
                if let leadingSymbol {
                    Image(systemName: leadingSymbol)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(leadingSymbolColor)
                }

                if isCopyable {
                    Text(text)
                        .font(font)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                } else {
                    Text(text)
                        .font(font)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(height: 24, alignment: alignment)
            .help(customHelp ?? "")
        }
    }

    // MARK: - UI.Input (Text, Password with Reveal Separator, Copyable with Copy Separator)

    struct Input: View {
        enum Kind {
            case text
            case password
            case copyable
        }

        let prompt: String
        @Binding var text: String
        var kind: Kind = .text
        var variant: UI.SurfaceVariant = .glass
        var alignment: TextAlignment = .leading
        var prefix: String? = nil
        var suffix: String? = nil
        var font: Font = .system(size: 13)
        var digitsOnlyMaxLength: Int? = nil
        var onSubmitAction: (() -> Void)? = nil

        @State private var isHovering = false
        @State private var isRevealed = false
        @State private var didCopy = false
        @State private var copyResetTask: Task<Void, Never>?
        @FocusState private var isFocused: Bool

        init(
            _ prompt: String,
            text: Binding<String>,
            kind: Kind = .text,
            variant: UI.SurfaceVariant = .glass,
            alignment: TextAlignment = .leading,
            prefix: String? = nil,
            suffix: String? = nil,
            font: Font = .system(size: 13),
            digitsOnlyMaxLength: Int? = nil,
            onSubmit: (() -> Void)? = nil
        ) {
            self.prompt = prompt
            self._text = text
            self.kind = kind
            self.variant = variant
            self.alignment = alignment
            self.prefix = prefix
            self.suffix = suffix
            self.font = font
            self.digitsOnlyMaxLength = digitsOnlyMaxLength
            self.onSubmitAction = onSubmit
        }

        /// Convenience initializer for read-only copyable Liquid Glass inputs (e.g. Remote URL).
        init(
            copyableText: String,
            variant: UI.SurfaceVariant = .glass,
            font: Font = .system(size: 12.5).monospaced()
        ) {
            self.prompt = ""
            self._text = .constant(copyableText)
            self.kind = .copyable
            self.variant = variant
            self.alignment = .leading
            self.prefix = nil
            self.suffix = nil
            self.font = font
            self.digitsOnlyMaxLength = nil
            self.onSubmitAction = nil
        }

        private var filteredBinding: Binding<String> {
            guard let maxLen = digitsOnlyMaxLength else { return $text }
            return Binding(
                get: { text },
                set: { newValue in
                    text = String(newValue.filter(\.isNumber).prefix(maxLen))
                }
            )
        }

        var body: some View {
            HStack(spacing: 0) {
                if let prefix {
                    Text(prefix)
                        .font(font)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }

                switch kind {
                case .text:
                    TextField("", text: filteredBinding, prompt: Text(prompt))
                        .labelsHidden()
                        .textFieldStyle(.plain)
                        .font(font)
                        .multilineTextAlignment(alignment)
                        .focused($isFocused)
                        .onSubmit { onSubmitAction?() }

                case .password:
                    Group {
                        if isRevealed {
                            TextField("", text: $text, prompt: Text(prompt))
                                .labelsHidden()
                        } else {
                            SecureField("", text: $text, prompt: Text(prompt))
                                .labelsHidden()
                        }
                    }
                    .textFieldStyle(.plain)
                    .font(font)
                    .multilineTextAlignment(alignment)
                    .focused($isFocused)
                    .onSubmit { onSubmitAction?() }

                    insetSeparator

                    SwiftUI.Button {
                        isRevealed.toggle()
                    } label: {
                        Image(systemName: isRevealed ? "eye.slash" : "eye")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.88))
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(isRevealed ? "Hide password" : "Show password")

                case .copyable:
                    Text(text)
                        .font(font)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: false)

                    insetSeparator

                    SwiftUI.Button {
                        copyToPasteboard()
                    } label: {
                        Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(didCopy ? .green : .primary.opacity(0.88))
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(didCopy ? "Copied" : "Copy")
                }

                if let suffix {
                    Text(suffix)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 6)
                        .fixedSize()
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, (kind == .password || kind == .copyable) ? 6 : 12)
            .frame(height: 30)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.14)) {
                    isHovering = hovering
                }
            }
            .glassCapsuleSurface(variant, isHovering: isHovering, isActive: isFocused)
            .onDisappear {
                copyResetTask?.cancel()
                copyResetTask = nil
            }
        }

        private var insetSeparator: some View {
            Rectangle()
                .fill(Color.primary.opacity(0.18))
                .frame(width: 1, height: 14)
                .padding(.leading, 8)
                .padding(.trailing, 4)
        }

        private func copyToPasteboard() {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            didCopy = true
            copyResetTask?.cancel()
            copyResetTask = Task {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                didCopy = false
            }
        }
    }

    // MARK: - UI.GlassTrack (Native macOS 27 Liquid Glass Tabs Picker)

    struct GlassTrack<Option: Hashable>: View {
        let options: [(title: String, value: Option)]
        @Binding var selection: Option

        var body: some View {
            let picker = Picker("", selection: $selection) {
                ForEach(options, id: \.value) { option in
                    Text(option.title)
                        .tag(option.value)
                }
            }
            .labelsHidden()
            .fixedSize()

#if compiler(>=6.4)
            if #available(macOS 27.0, *) {
                picker
                    .pickerStyle(.tabs)
                    .controlSize(.large)
                    .buttonBorderShape(.capsule)
            } else {
                picker
                    .pickerStyle(.segmented)
            }
#else
            picker
                .pickerStyle(.segmented)
#endif
        }
    }
}

extension UI.SelectOption: Sendable where Value: Sendable {}

extension UI.Button where Label == Text {
    init(
        _ title: String,
        variant: Variant = .glass,
        size: UI.Size = .regular,
        isBusy: Bool = false,
        isDisabled: Bool = false,
        minWidth: CGFloat? = nil,
        action: @escaping () -> Void
    ) {
        self.init(
            variant: variant,
            size: size,
            isBusy: isBusy,
            isDisabled: isDisabled,
            minWidth: minWidth,
            action: action,
            label: { Text(title) }
        )
    }
}

// MARK: - Private Liquid Glass Capsule Surface Modifier

private struct GlassCapsuleSurfaceModifier: ViewModifier {
    let variant: UI.SurfaceVariant
    let isHovering: Bool
    let isActive: Bool

    @AppStorage("useLiquidGlassControls") private var useLiquidGlassControls = true

    private var shouldShowGlass: Bool {
        switch variant {
        case .glass: true
        case .ghost: isHovering || isActive
        }
    }

    func body(content: Content) -> some View {
        if useLiquidGlassControls, #available(macOS 26.0, *) {
            content
                .glassEffect(shouldShowGlass ? .regular.interactive() : .identity, in: .capsule)
        } else {
            content
                .background(
                    shouldShowGlass ? Color.primary.opacity(0.08) : .clear,
                    in: Capsule()
                )
        }
    }
}

private extension View {
    func glassCapsuleSurface(
        _ variant: UI.SurfaceVariant,
        isHovering: Bool,
        isActive: Bool = false
    ) -> some View {
        modifier(GlassCapsuleSurfaceModifier(variant: variant, isHovering: isHovering, isActive: isActive))
    }
}
