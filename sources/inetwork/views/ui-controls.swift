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

// MARK: - App Button Style

enum AppButtonKind {
    case primary
    case secondary
    case quiet
}

enum AppButtonSize {
    case small
    case regular

    var height: CGFloat {
        switch self {
        case .small: 22
        case .regular: 25
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .small: 9
        case .regular: 11
        }
    }

    var font: Font {
        switch self {
        case .small: .system(size: 11.5, weight: .medium)
        case .regular: .system(size: 12, weight: .medium)
        }
    }

    var pressedScale: CGFloat {
        switch self {
        case .small: 0.94
        case .regular: 0.95
        }
    }
}

struct AppButtonStyle: ButtonStyle {
    var kind: AppButtonKind = .secondary
    var size: AppButtonSize = .regular
    var tint: Color? = nil
    var iconSquare: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, kind: kind, size: size, tint: tint, iconSquare: iconSquare)
    }

    private struct Face: View {
        let configuration: Configuration
        let kind: AppButtonKind
        let size: AppButtonSize
        let tint: Color?
        let iconSquare: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hovering = false

        private var pressed: Bool { configuration.isPressed }
        private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 7, style: .continuous) }

        var body: some View {
            configuration.label
                .font(size.font)
                .lineLimit(1)
                .foregroundStyle(ink)
                .padding(.horizontal, iconSquare ? 0 : size.horizontalPadding)
                .frame(minWidth: iconSquare ? size.height : nil, minHeight: size.height)
                .background(shape.fill(fill))
                .contentShape(shape)
                .scaleEffect(pressed ? size.pressedScale : 1)
                .animation(pressed ? .spring(duration: 0.16, bounce: 0) : .spring(duration: 0.28, bounce: 0), value: pressed)
                .opacity(enabled ? 1 : 0.65)
                .onHover { hovering = $0 && enabled }
                .animation(.easeOut(duration: 0.12), value: hovering)
        }

        private var ink: Color {
            switch kind {
            case .primary: tint == nil ? Color(nsColor: .windowBackgroundColor) : .white
            case .secondary: tint ?? Color(nsColor: .labelColor)
            case .quiet: tint ?? (hovering || pressed ? Color(nsColor: .labelColor) : Color(nsColor: .secondaryLabelColor))
            }
        }

        private var fill: Color {
            switch kind {
            case .primary:
                (tint ?? Color(nsColor: .labelColor)).opacity(pressed ? 0.75 : hovering ? 0.86 : 1.0)
            case .secondary:
                Color(nsColor: .labelColor).opacity(pressed ? 0.15 : hovering ? 0.11 : 0.07)
            case .quiet:
                Color(nsColor: .labelColor).opacity(pressed ? 0.10 : hovering ? 0.06 : 0)
            }
        }
    }
}

extension ButtonStyle where Self == AppButtonStyle {
    static var dangerTint: Color { Color(red: 1.0, green: 0.37, blue: 0.34) }

    static func appButton(_ kind: AppButtonKind = .secondary, size: AppButtonSize = .regular, tint: Color? = nil, iconSquare: Bool = false) -> AppButtonStyle {
        AppButtonStyle(kind: kind, size: size, tint: tint, iconSquare: iconSquare)
    }
}

// MARK: - Full-Width Page Layout & Grouped Card Primitives

struct PageScrollContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.top, 20)
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .font(.system(size: 13))
    }
}

struct GroupedCard<Header: View, Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    private let hasHeader: Bool
    @ViewBuilder let header: () -> Header
    @ViewBuilder let content: () -> Content

    init(@ViewBuilder header: @escaping () -> Header, @ViewBuilder content: @escaping () -> Content) {
        self.hasHeader = true
        self.header = header
        self.content = content
    }

    var body: some View {
        if hasHeader {
            VStack(alignment: .leading, spacing: 10) {
                header()
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .padding(.leading, 10)

                cardBody
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            cardBody
        }
    }

    private var cardBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 0.75)
        )
    }

    private var cardFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.045) : Color.white.opacity(0.78)
    }

    private var cardBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.075) : Color.black.opacity(0.07)
    }
}

extension GroupedCard where Header == EmptyView {
    init(@ViewBuilder content: @escaping () -> Content) {
        self.hasHeader = false
        self.header = { EmptyView() }
        self.content = content
    }
}

extension GroupedCard where Header == Text {
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.hasHeader = true
        self.header = { Text(title) }
        self.content = content
    }
}

struct CardRow<Content: View>: View {
    var verticalPadding: CGFloat = 10
    @ViewBuilder let content: () -> Content

    init(verticalPadding: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.verticalPadding = verticalPadding
        self.content = content
    }

    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, verticalPadding)
    }
}

struct CardDivider: View {
    var body: some View {
        Divider()
            .padding(.horizontal, 14)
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

// MARK: - DropSelect (Borderless Select with optional leading icon + hover background)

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

struct DropSelect<Option: Hashable>: View {
    let title: String
    let options: [SelectOption<Option>]
    @Binding var selection: Option

    @State private var hovering = false
    @State private var isOpen = false
    @State private var anchorView: NSView?

    init(_ title: String, options: [SelectOption<Option>], selection: Binding<Option>) {
        self.title = title
        self.options = options
        self._selection = selection
    }

    init(_ title: String, options: [(title: String, value: Option)], selection: Binding<Option>) {
        self.title = title
        self.options = options.map { SelectOption($0.title, value: $0.value) }
        self._selection = selection
    }

    private var selectedOption: SelectOption<Option>? {
        options.first(where: { $0.value == selection })
    }

    var body: some View {
        Button {
            openMenu()
        } label: {
            HStack(spacing: 6) {
                if let symbol = selectedOption?.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Text(selectedOption?.title ?? "")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(isOpen ? 0.11 : hovering ? 0.07 : 0))
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .background(AnchorCaptureView(view: $anchorView))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel(title)
    }

    @MainActor
    private func openMenu() {
        guard let anchor = anchorView else { return }
        let menu = NSMenu()
        let coordinator = MenuActionCoordinator<Option>(options: options) { picked in
            selection = picked
        }
        objc_setAssociatedObject(menu, "coordinator", coordinator, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

        for (index, option) in options.enumerated() {
            let item = NSMenuItem(title: option.title, action: #selector(MenuActionCoordinator<Option>.picked(_:)), keyEquivalent: "")
            item.target = coordinator
            item.tag = index
            item.state = (option.value == selection) ? .on : .off
            if let symbol = option.symbol {
                let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
                item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: option.title)?.withSymbolConfiguration(config)
            }
            menu.addItem(item)
        }

        isOpen = true
        let origin = NSPoint(x: 0, y: anchor.bounds.height + 4)
        menu.popUp(positioning: nil, at: origin, in: anchor)
        isOpen = false
    }
}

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

// MARK: - ComboSelect (Preset Dropdown + Inline Manual Input)

struct ComboSelect: View {
    let presets: [SelectOption<Int>]
    @Binding var value: Int
    var placeholder: String = ""
    var suffix: String? = nil
    var minValue: Int = 1
    var maxValue: Int = 65535
    var maxDigits: Int = 5
    var width: CGFloat = 176
    var displayValueOnly: Bool = false
    var onPresetSelected: ((Int) -> Void)? = nil
    var onCommitManual: ((Int) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var isManualMode = false
    @State private var manualText = ""
    @State private var hovering = false
    @State private var isOpen = false
    @State private var anchorView: NSView?
    @State private var clickOutsideMonitor: Any?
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
        return placeholder.isEmpty ? "Select" : placeholder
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
        Button {
            openMenu()
        } label: {
            HStack(spacing: 6) {
                Text(displayTitle)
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
                    .fill(Color.primary.opacity(isOpen ? 0.12 : hovering ? 0.07 : 0))
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .background(AnchorCaptureView(view: $anchorView))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private var manualInputBody: some View {
        HStack(spacing: 4) {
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
            .font(.system(size: 12.5, weight: .medium).monospacedDigit())
            .focused($isInputFocused)
            .focusEffectDisabled()
            .onSubmit { commitManual() }
            .onExitCommand { exitManual() }

            if let suffix {
                Text(suffix)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }

            Button {
                openMenu()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Choose a preset")
        }
        .padding(.horizontal, 8)
        .frame(width: width, height: 26)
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
        .background(AnchorCaptureView(view: $anchorView))
        .onChange(of: isInputFocused) { _, focused in
            if !focused && isManualMode {
                commitManual()
            }
        }
        .onDisappear {
            removeOutsideClickMonitor()
        }
    }

    private func enterManualMode() {
        manualText = value > 0 ? "\(value)" : ""
        isManualMode = true
        installOutsideClickMonitor()
        DispatchQueue.main.async {
            isInputFocused = true
        }
    }

    private func commitManual() {
        removeOutsideClickMonitor()
        let trimmed = manualText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parsed = Int(trimmed), parsed >= minValue && parsed <= maxValue {
            value = parsed
            onCommitManual?(parsed)
        }
        isManualMode = false
        isInputFocused = false
    }

    private func exitManual() {
        removeOutsideClickMonitor()
        isManualMode = false
        isInputFocused = false
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        clickOutsideMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            guard isManualMode, let anchor = anchorView else { return event }
            let locInView = anchor.convert(event.locationInWindow, from: nil)
            if !anchor.bounds.contains(locInView) {
                commitManual()
            }
            return event
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = clickOutsideMonitor {
            NSEvent.removeMonitor(monitor)
            clickOutsideMonitor = nil
        }
    }

    @MainActor
    private func openMenu() {
        guard let anchor = anchorView else { return }
        let menu = NSMenu()
        let manualSentinel = Int.min
        let allOptions = presets + [SelectOption("Manual", value: manualSentinel)]
        let coordinator = MenuActionCoordinator<Int>(options: allOptions) { picked in
            if picked == manualSentinel {
                enterManualMode()
            } else {
                isManualMode = false
                isInputFocused = false
                value = picked
                onPresetSelected?(picked)
            }
        }
        objc_setAssociatedObject(menu, "coordinator", coordinator, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

        for (index, option) in presets.enumerated() {
            let item = NSMenuItem(title: option.title, action: #selector(MenuActionCoordinator<Int>.picked(_:)), keyEquivalent: "")
            item.target = coordinator
            item.tag = index
            item.state = (!isManualMode && option.value == value) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let manualItem = NSMenuItem(title: "Manual", action: #selector(MenuActionCoordinator<Int>.picked(_:)), keyEquivalent: "")
        manualItem.target = coordinator
        manualItem.tag = presets.count
        manualItem.state = (isManualMode || matchingPreset == nil) ? .on : .off
        menu.addItem(manualItem)

        isOpen = true
        let originY: CGFloat = anchor.isFlipped ? (anchor.bounds.height + 4) : -4
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: originY), in: anchor)
        isOpen = false
    }
}

// MARK: - BandwidthLimitSelect (Neutral Speed Limit Picker + Manual Input)

struct BandwidthLimitSelect: View {
    let activeLimitKBps: Int
    let presetsKBps: [Int]
    let unit: SpeedUnit
    let onSelectLimit: (Int) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var hovering = false
    @State private var isOpen = false
    @State private var isManualMode = false
    @State private var manualText = ""
    @State private var anchorView: NSView?
    @State private var clickOutsideMonitor: Any?
    @FocusState private var isInputFocused: Bool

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
        if isManualMode {
            HStack(spacing: 3) {
                TextField("", text: Binding(
                    get: { manualText },
                    set: { manualText = String($0.filter(\.isNumber).prefix(5)) }
                ))
                .labelsHidden()
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .focused($isInputFocused)
                .focusEffectDisabled()
                .onSubmit { commitManual() }
                .onExitCommand { cancelManual() }

                Text("KB/s")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            .padding(.horizontal, 6)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.36), lineWidth: 1)
            )
            .background(AnchorCaptureView(view: $anchorView))
            .onChange(of: isInputFocused) { _, focused in
                if !focused && isManualMode {
                    commitManual()
                }
            }
            .onDisappear {
                removeOutsideClickMonitor()
            }
        } else {
            Button {
                openMenu()
            } label: {
                HStack(spacing: 4) {
                    Text(NetworkFormatting.formatLimit(kbps: activeLimitKBps, unit: unit))
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(isLimited ? .primary : .secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 7.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 7)
                .frame(minHeight: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(isOpen ? 0.11 : hovering ? 0.07 : 0))
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .background(AnchorCaptureView(view: $anchorView))
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
        }
    }

    private func enterManualMode() {
        manualText = isLimited ? "\(activeLimitKBps)" : ""
        isManualMode = true
        installOutsideClickMonitor()
        DispatchQueue.main.async {
            isInputFocused = true
        }
    }

    private func commitManual() {
        removeOutsideClickMonitor()
        let trimmed = manualText.trimmingCharacters(in: .whitespacesAndNewlines)
        isManualMode = false
        isInputFocused = false
        if let parsed = Int(trimmed), parsed > 0, parsed < AppConfig.tendaUnlimitedKBps, parsed != activeLimitKBps {
            onSelectLimit(parsed)
        }
    }

    private func cancelManual() {
        removeOutsideClickMonitor()
        isManualMode = false
        isInputFocused = false
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        clickOutsideMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            guard isManualMode, let anchor = anchorView else { return event }
            let locInView = anchor.convert(event.locationInWindow, from: nil)
            if !anchor.bounds.contains(locInView) {
                commitManual()
            }
            return event
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = clickOutsideMonitor {
            NSEvent.removeMonitor(monitor)
            clickOutsideMonitor = nil
        }
    }

    @MainActor
    private func openMenu() {
        guard let anchor = anchorView else { return }
        let menu = NSMenu()
        let manualSentinel = Int.min
        let presetOptions = options
        let allOptions = presetOptions + [SelectOption("Manual", value: manualSentinel)]
        let current = isLimited ? activeLimitKBps : 0
        let coordinator = MenuActionCoordinator<Int>(options: allOptions) { picked in
            if picked == manualSentinel {
                enterManualMode()
            } else {
                onSelectLimit(picked)
            }
        }
        objc_setAssociatedObject(menu, "coordinator", coordinator, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

        for (index, option) in presetOptions.enumerated() {
            let item = NSMenuItem(title: option.title, action: #selector(MenuActionCoordinator<Int>.picked(_:)), keyEquivalent: "")
            item.target = coordinator
            item.tag = index
            item.state = (option.value == current) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let manualItem = NSMenuItem(title: "Manual", action: #selector(MenuActionCoordinator<Int>.picked(_:)), keyEquivalent: "")
        manualItem.target = coordinator
        manualItem.tag = presetOptions.count
        manualItem.state = .off
        menu.addItem(manualItem)

        isOpen = true
        let originY: CGFloat = anchor.isFlipped ? (anchor.bounds.height + 4) : -4
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: originY), in: anchor)
        isOpen = false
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

// MARK: - CopyableField (Hover Pill + Copy Icon)

struct CopyableField: View {
    let text: String
    var isCopyable: Bool = true
    var font: Font = .system(size: 12).monospacedDigit()
    var alignment: Alignment = .leading
    var leadingSymbol: String? = nil
    var leadingSymbolColor: Color = .secondary
    var customHelp: String? = nil

    @State private var hovering = false
    @State private var copied = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        if isCopyable {
            Button {
                copyToPasteboard()
            } label: {
                Group {
                    if alignment == .center {
                        Text(text)
                            .font(font)
                            .foregroundStyle(hovering || copied ? .primary : .secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 17)
                            .overlay(alignment: .leading) {
                                if let leadingSymbol {
                                    Image(systemName: leadingSymbol)
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(leadingSymbolColor)
                                        .padding(.leading, 4)
                                }
                            }
                            .overlay(alignment: .trailing) {
                                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(copied ? Color.green : Color.secondary)
                                    .opacity(hovering || copied ? 1 : 0)
                                    .padding(.trailing, 3)
                            }
                    } else {
                        HStack(spacing: 5) {
                            if let leadingSymbol {
                                Image(systemName: leadingSymbol)
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(leadingSymbolColor)
                            }

                            Text(text)
                                .font(font)
                                .foregroundStyle(hovering || copied ? .primary : .secondary)
                                .lineLimit(1)

                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(copied ? Color.green : Color.secondary)
                                .opacity(hovering || copied ? 1 : 0)
                                .frame(width: 12)
                        }
                        .padding(.horizontal, 7)
                    }
                }
                .frame(height: 24, alignment: alignment)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(hovering ? 0.07 : 0))
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .animation(.easeOut(duration: 0.12), value: copied)
            .help(copied ? "Copied" : (customHelp ?? "Click to copy"))
            .onDisappear { resetTask?.cancel() }
        } else {
            Text(text)
                .font(font)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .frame(height: 24, alignment: alignment)
        }
    }

    private func copyToPasteboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        copied = true
        resetTask?.cancel()
        resetTask = Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}

// MARK: - AppTextField & AppSecureField (Hover Pill + Active Border)

struct AppTextField: View {
    let prompt: String
    @Binding var text: String
    var alignment: TextAlignment = .trailing
    var suffix: String? = nil

    @FocusState private var isFocused: Bool
    @State private var hovering = false

    init(_ prompt: String, text: Binding<String>, alignment: TextAlignment = .trailing, suffix: String? = nil) {
        self.prompt = prompt
        self._text = text
        self.alignment = alignment
        self.suffix = suffix
    }

    var body: some View {
        HStack(spacing: 4) {
            TextField("", text: $text, prompt: Text(prompt))
                .labelsHidden()
                .textFieldStyle(.plain)
                .multilineTextAlignment(alignment)
                .font(.system(size: 13))
                .focused($isFocused)
                .focusEffectDisabled()

            if let suffix {
                Text(suffix)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(isFocused ? 0.06 : hovering ? 0.07 : 0))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.primary.opacity(isFocused ? 0.36 : 0), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onTapGesture { isFocused = true }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.easeOut(duration: 0.12), value: isFocused)
    }
}

struct AppSecureField: View {
    let prompt: String
    @Binding var text: String
    var alignment: TextAlignment = .trailing
    var showRevealToggle: Bool = false

    @FocusState private var isFocused: Bool
    @State private var hovering = false
    @State private var isRevealed = false

    init(
        _ prompt: String,
        text: Binding<String>,
        alignment: TextAlignment = .trailing,
        showRevealToggle: Bool = false
    ) {
        self.prompt = prompt
        self._text = text
        self.alignment = alignment
        self.showRevealToggle = showRevealToggle
    }

    var body: some View {
        HStack(spacing: 6) {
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
            .multilineTextAlignment(alignment)
            .font(.system(size: 13))
            .focused($isFocused)
            .focusEffectDisabled()

            if showRevealToggle {
                Button {
                    isRevealed.toggle()
                } label: {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(isFocused ? 0.06 : hovering ? 0.07 : 0))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.primary.opacity(isFocused ? 0.36 : 0), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onTapGesture { isFocused = true }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.easeOut(duration: 0.12), value: isFocused)
    }
}

// MARK: - GlassTrack (Sliding Pill Tab Switcher for Theme)

struct GlassTrack<Option: Hashable>: View {
    let options: [(title: String, value: Option)]
    @Binding var selection: Option

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var index: Int {
        options.firstIndex(where: { $0.value == selection }) ?? 0
    }

    var body: some View {
        let height: CGFloat = 26
        let inset: CGFloat = 3
        let inner = RoundedRectangle(cornerRadius: height / 2, style: .continuous)
        let outer = RoundedRectangle(cornerRadius: height / 2 + inset, style: .continuous)

        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                Button {
                    selection = option.value
                } label: {
                    ZStack {
                        ForEach(options, id: \.value) { other in
                            Text(other.title)
                                .font(.system(size: 12, weight: .medium))
                                .hidden()
                        }
                        Text(option.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(selection == option.value ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .contentShape(inner)
                }
                .buttonStyle(.plain)
            }
        }
        .background(alignment: .leading) {
            GeometryReader { geo in
                let width = geo.size.width / CGFloat(max(options.count, 1))
                inner
                    .fill(scheme == .dark ? Color.white.opacity(0.15) : Color.white.opacity(0.94))
                    .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.10), radius: 2, y: 1)
                    .frame(width: width)
                    .offset(x: width * CGFloat(index))
                    .animation(.snappy(duration: 0.22), value: selection)
            }
            .allowsHitTesting(false)
        }
        .padding(inset)
        .background {
            if #available(macOS 26.0, *), !reduceTransparency {
                Color.clear.glassEffect(.regular, in: outer)
            } else {
                outer.fill(Color(nsColor: .controlBackgroundColor))
            }
        }
    }
}
