import AppKit
import SwiftUI

// MARK: - App Appearance (System / Light / Dark)

enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    @MainActor
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

// MARK: - Shared Liquid Glass Surface Variant

enum GlassSurfaceVariant {
    /// Always shows the Liquid Glass capsule background (default).
    case glass
    /// Transparent at rest; reveals the Liquid Glass capsule background on hover or focus.
    case ghost
}

private struct GlassCapsuleSurfaceModifier: ViewModifier {
    let variant: GlassSurfaceVariant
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
        _ variant: GlassSurfaceVariant,
        isHovering: Bool,
        isActive: Bool = false
    ) -> some View {
        modifier(GlassCapsuleSurfaceModifier(variant: variant, isHovering: isHovering, isActive: isActive))
    }
}

// MARK: - Unified App Button (Liquid Glass on macOS 26+, Native Fallback on macOS 15)

enum AppButtonVariant {
    /// Standard Liquid Glass button (`.glass` on macOS 26+, `.bordered` on macOS 15).
    case glass
    /// Prominent tinted Liquid Glass button (`.glassProminent` on macOS 26+, `.borderedProminent` on macOS 15).
    case prominent
    /// Destructive Liquid Glass button (`.glass` + red tint on macOS 26+, `.bordered` + red tint on macOS 15).
    case destructive
    /// Transparent at rest; shows Liquid Glass capsule background on hover.
    case ghost
}

enum AppButtonSize {
    case small
    case regular
}

struct AppButton<Label: View>: View {
    static var dangerTint: Color { Color(red: 1.0, green: 0.37, blue: 0.34) }

    let variant: AppButtonVariant
    let size: AppButtonSize
    let isBusy: Bool
    let isDisabled: Bool
    let minWidth: CGFloat?
    let action: () -> Void
    private let label: Label

    @State private var isHovering = false
    @AppStorage("useLiquidGlassControls") private var useLiquidGlassControls = true

    init(
        variant: AppButtonVariant = .glass,
        size: AppButtonSize = .regular,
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

            Button(action: action) {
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
                Button(action: action) {
                    buttonContent
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(glassControlSize)
                .disabled(isDisabled)
            case .prominent:
                Button(action: action) {
                    buttonContent
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(glassControlSize)
                .disabled(isDisabled)
            case .destructive:
                let height: CGFloat = (size == .small) ? 22 : 28
                let horizontalPadding: CGFloat = (size == .small) ? 9 : 14

                Button(action: action) {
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
                Button(action: action) {
                    buttonContent
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(legacyControlSize)
                .disabled(isDisabled)
            case .prominent:
                Button(action: action) {
                    buttonContent
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(legacyControlSize)
                .disabled(isDisabled)
            case .destructive:
                let height: CGFloat = (size == .small) ? 22 : 26
                let horizontalPadding: CGFloat = (size == .small) ? 9 : 12

                Button(action: action) {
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

extension AppButton where Label == Text {
    init(
        _ title: String,
        variant: AppButtonVariant = .glass,
        size: AppButtonSize = .regular,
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

// MARK: - Settings Row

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

// MARK: - Select Option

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

extension SelectOption: Sendable where Value: Sendable {}

// MARK: - AppSelect (Variant 1: Predefined Options Select)

struct AppSelect<Option: Hashable>: View {
    let title: String
    let options: [SelectOption<Option>]
    @Binding var selection: Option
    var variant: GlassSurfaceVariant = .glass
    var size: AppButtonSize = .regular

    @State private var isHovering = false

    init(
        _ title: String,
        options: [SelectOption<Option>],
        selection: Binding<Option>,
        variant: GlassSurfaceVariant = .glass,
        size: AppButtonSize = .regular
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
        variant: GlassSurfaceVariant = .glass,
        size: AppButtonSize = .regular
    ) {
        self.title = title
        self.options = options.map { SelectOption($0.title, value: $0.value) }
        self._selection = selection
        self.variant = variant
        self.size = size
    }

    private var selectedOption: SelectOption<Option>? {
        options.first { $0.value == selection }
    }

    var body: some View {
        let height: CGFloat = (size == .small) ? 24 : 28
        let horizontalPadding: CGFloat = (size == .small) ? 9 : 12
        let fontSize: CGFloat = (size == .small) ? 12 : 13

        Menu {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Button {
                    selection = option.value
                } label: {
                    if selection == option.value {
                        Label(option.title, systemImage: "checkmark")
                    } else if let symbol = option.symbol {
                        Label(option.title, systemImage: symbol)
                    } else {
                        Text(option.title)
                    }
                }
            }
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

// MARK: - AppManualSelect (Variant 2: Preset Select + Manual Numeric Input)

struct AppManualSelect: View {
    let presets: [SelectOption<Int>]
    @Binding var value: Int
    var variant: GlassSurfaceVariant = .glass
    var size: AppButtonSize = .regular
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

    private var matchingPreset: SelectOption<Int>? {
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
            ForEach(Array(presets.enumerated()), id: \.offset) { _, option in
                Button {
                    isManualMode = false
                    isInputFocused = false
                    value = option.value
                    onPresetSelected?(option.value)
                } label: {
                    let itemTitle = displayValueOnly ? "\(option.value)" : option.title
                    if option.value == value {
                        Label(itemTitle, systemImage: "checkmark")
                    } else {
                        Text(itemTitle)
                    }
                }
            }

            Divider()

            Button("Manual…") {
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

            Button {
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
        DispatchQueue.main.async {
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

// MARK: - AppPrefixedManualSelect (Variant 3: Preset Select + Prefixed Manual Input)

struct AppPrefixedManualSelect: View {
    let prefix: String
    let options: [SelectOption<String>]
    @Binding var suffixText: String
    var placeholder: String = "100"
    var maxDigits: Int = 3
    var variant: GlassSurfaceVariant = .glass

    @State private var isHovering = false
    @State private var isManualMode = false
    @FocusState private var isInputFocused: Bool

    private var currentFullValue: String {
        let trimmed = suffixText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return "\(prefix)\(trimmed)"
    }

    private var matchedOption: SelectOption<String>? {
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
            Button("Manual…") {
                isHovering = false
                isManualMode = true
                DispatchQueue.main.async {
                    isInputFocused = true
                }
            }

            Divider()

            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Button {
                    isManualMode = false
                    isInputFocused = false
                    if let last = option.value.split(separator: ".").last {
                        suffixText = String(last)
                    }
                } label: {
                    if option.value == currentFullValue {
                        Label(option.title, systemImage: "checkmark")
                    } else if let symbol = option.symbol {
                        Label(option.title, systemImage: symbol)
                    } else {
                        Text(option.title)
                    }
                }
            }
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
                    ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                        Button {
                            isManualMode = false
                            isInputFocused = false
                            if let last = option.value.split(separator: ".").last {
                                suffixText = String(last)
                            }
                        } label: {
                            if let symbol = option.symbol {
                                Label(option.title, systemImage: symbol)
                            } else {
                                Text(option.title)
                            }
                        }
                    }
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

// MARK: - BandwidthLimitSelect (Speed Limit Picker + Manual Input)

struct BandwidthLimitSelect: View {
    let activeLimitKBps: Int
    let presetsKBps: [Int]
    let unit: SpeedUnit
    var variant: GlassSurfaceVariant = .glass
    var size: AppButtonSize = .small
    var dimWhenUnlimited: Bool = true
    let onSelectLimit: (Int) -> Void

    private var options: [SelectOption<Int>] {
        var values = [0] + presetsKBps.filter { $0 > 0 && $0 < AppConfig.tendaUnlimitedKBps }
        if activeLimitKBps > 0 && activeLimitKBps < AppConfig.tendaUnlimitedKBps && !values.contains(activeLimitKBps) {
            values.append(activeLimitKBps)
        }
        let sorted = Array(Set(values)).sorted()
        return sorted.map { SelectOption(NetworkFormatting.formatLimit(kbps: $0, unit: unit), value: $0) }
    }

    private var isLimited: Bool {
        activeLimitKBps > 0 && activeLimitKBps < AppConfig.tendaUnlimitedKBps
    }

    var body: some View {
        AppManualSelect(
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

// MARK: - Menu Helpers & Anchor Capture (Used by SortableColumnHeader)

final class MenuActionCoordinator<Option: Hashable>: NSObject {
    let options: [SelectOption<Option>]
    let onPick: (Option) -> Void

    init(options: [SelectOption<Option>], onPick: @escaping (Option) -> Void) {
        self.options = options
        self.onPick = onPick
    }

    @objc func picked(_ sender: NSMenuItem) {
        guard options.indices.contains(sender.tag) else { return }
        onPick(options[sender.tag].value)
    }
}

struct AnchorCaptureView: NSViewRepresentable {
    @Binding var view: NSView?

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { self.view = v }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if view !== nsView {
            DispatchQueue.main.async { self.view = nsView }
        }
    }
}

// MARK: - Reusable Sortable Table Column Header (Single-Click)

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
    let direction: SortDirection
    var alignment: Alignment = .center
    let onSelect: (Column, SortDirection) -> Void

    @State private var anchorView: NSView?
    @State private var hovering = false
    @State private var isOpen = false

    private var isActive: Bool {
        activeColumn == column
    }

    var body: some View {
        Button {
            openSortMenu()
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
                    .fill(Color.primary.opacity(isOpen ? 0.10 : hovering ? 0.06 : 0))
            )
            .background(AnchorCaptureView(view: $anchorView))
            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: alignment)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help("Click to sort by \(title)")
    }

    @MainActor
    private func openSortMenu() {
        guard let anchor = anchorView else { return }
        let menu = NSMenu()
        let options: [SelectOption<SortDirection>] = [
            SelectOption("Ascending Order", value: .ascending),
            SelectOption("Descending Order", value: .descending)
        ]
        let coordinator = MenuActionCoordinator<SortDirection>(options: options) { picked in
            onSelect(column, picked)
        }
        objc_setAssociatedObject(menu, "coordinator", coordinator, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

        for (index, option) in options.enumerated() {
            let item = NSMenuItem(title: option.title, action: #selector(MenuActionCoordinator<SortDirection>.picked(_:)), keyEquivalent: "")
            item.target = coordinator
            item.tag = index
            item.state = (isActive && direction == option.value) ? .on : .off
            menu.addItem(item)
        }

        isOpen = true
        let originY: CGFloat = anchor.isFlipped ? (anchor.bounds.height + 4) : -4
        let origin = NSPoint(x: 0, y: originY)
        menu.popUp(positioning: nil, at: origin, in: anchor)
        isOpen = false
    }
}

// MARK: - CopyableField (Native Text Selection + Optional Leading Pin Icon)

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

// MARK: - Unified AppInput (Text, Password with Reveal Separator, Copyable with Copy Separator)

enum AppInputKind {
    case text
    case password
    case copyable
}

struct AppInput: View {
    let prompt: String
    @Binding var text: String
    var kind: AppInputKind = .text
    var variant: GlassSurfaceVariant = .glass
    var alignment: TextAlignment = .leading
    var prefix: String? = nil
    var suffix: String? = nil
    var font: Font = .system(size: 13)
    var digitsOnlyMaxLength: Int? = nil
    var onSubmitAction: (() -> Void)? = nil

    @State private var isHovering = false
    @State private var isRevealed = false
    @State private var didCopy = false
    @FocusState private var isFocused: Bool

    init(
        _ prompt: String,
        text: Binding<String>,
        kind: AppInputKind = .text,
        variant: GlassSurfaceVariant = .glass,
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
        variant: GlassSurfaceVariant = .glass,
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

                Button {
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

                Button {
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
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            didCopy = false
        }
    }
}

// MARK: - GlassTrack (Native macOS 27 Liquid Glass Tabs Picker)

struct GlassTrack<Option: Hashable>: View {
    let options: [(title: String, value: Option)]
    @Binding var selection: Option

    var body: some View {
        let picker = Picker("", selection: $selection) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Text(option.title)
                    .tag(option.value)
            }
        }
        .labelsHidden()
        .fixedSize()

        if #available(macOS 27.0, *) {
            picker
                .pickerStyle(.tabs)
                .controlSize(.large)
                .buttonBorderShape(.capsule)
        } else {
            picker
                .pickerStyle(.segmented)
        }
    }
}
