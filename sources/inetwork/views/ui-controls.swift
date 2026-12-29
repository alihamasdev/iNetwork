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

struct AppButtonStyle: PrimitiveButtonStyle {
    var kind: AppButtonKind = .secondary
    var size: AppButtonSize = .regular
    var tint: Color? = nil
    var iconSquare: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let controlSize: ControlSize = (size == .small) ? .small : .regular
        switch kind {
        case .primary:
            Button(action: configuration.trigger) {
                configuration.label
            }
            .buttonStyle(.borderedProminent)
            .controlSize(controlSize)
            .tint(tint)
        case .secondary:
            Button(action: configuration.trigger) {
                if let tint {
                    configuration.label
                        .foregroundStyle(tint)
                } else {
                    configuration.label
                }
            }
            .buttonStyle(.bordered)
            .controlSize(controlSize)
        case .quiet:
            Button(action: configuration.trigger) {
                if let tint {
                    configuration.label
                        .foregroundStyle(tint)
                } else {
                    configuration.label
                }
            }
            .buttonStyle(.borderless)
            .controlSize(controlSize)
        }
    }
}

extension PrimitiveButtonStyle where Self == AppButtonStyle {
    static var dangerTint: Color { Color(red: 1.0, green: 0.37, blue: 0.34) }

    static func appButton(_ kind: AppButtonKind = .secondary, size: AppButtonSize = .regular, tint: Color? = nil, iconSquare: Bool = false) -> AppButtonStyle {
        AppButtonStyle(kind: kind, size: size, tint: tint, iconSquare: iconSquare)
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

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                if let symbol = option.symbol {
                    Label(option.title, systemImage: symbol)
                        .tag(option.value)
                } else {
                    Text(option.title)
                        .tag(option.value)
                }
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
        .accessibilityLabel(title)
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

    private var manualSentinel: Int { Int.min }

    private var pickerSelection: Binding<Int> {
        Binding(
            get: { value },
            set: { picked in
                if picked == manualSentinel {
                    enterManualMode()
                } else {
                    isManualMode = false
                    isInputFocused = false
                    value = picked
                    onPresetSelected?(picked)
                }
            }
        )
    }

    private var dropdownBody: some View {
        Picker("", selection: pickerSelection) {
            if matchingPreset == nil && value > 0 {
                Text(displayTitle).tag(value)
            }
            ForEach(Array(presets.enumerated()), id: \.offset) { _, option in
                Text(displayValueOnly ? "\(option.value)" : option.title)
                    .tag(option.value)
            }
            Divider()
            Text("Manual").tag(manualSentinel)
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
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
            .font(.system(size: 13).monospacedDigit())
            .focused($isInputFocused)
            .onSubmit { commitManual() }
            .onExitCommand { exitManual() }

            if let suffix {
                Text(suffix)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }

            Button {
                openMenu()
            } label: {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Choose a preset")
        }
        .frame(width: width)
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

    private var manualSentinel: Int { Int.min }

    private var pickerSelection: Binding<Int> {
        Binding(
            get: { isLimited ? activeLimitKBps : 0 },
            set: { picked in
                if picked == manualSentinel {
                    enterManualMode()
                } else {
                    onSelectLimit(picked)
                }
            }
        )
    }

    var body: some View {
        if isManualMode {
            HStack(spacing: 4) {
                TextField("", text: Binding(
                    get: { manualText },
                    set: { manualText = String($0.filter(\.isNumber).prefix(5)) }
                ))
                .labelsHidden()
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 12).monospacedDigit())
                .focused($isInputFocused)
                .onSubmit { commitManual() }
                .onExitCommand { cancelManual() }

                Text("KB/s")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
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
            Picker("", selection: pickerSelection) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                    Text(option.title)
                        .tag(option.value)
                }
                Divider()
                Text("Manual").tag(manualSentinel)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .opacity(isLimited ? 1.0 : 0.55)
            .fixedSize()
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

// MARK: - AppTextField & AppSecureField (Native macOS)

struct AppTextField: View {
    let prompt: String
    @Binding var text: String
    var alignment: TextAlignment = .trailing
    var suffix: String? = nil

    init(_ prompt: String, text: Binding<String>, alignment: TextAlignment = .trailing, suffix: String? = nil) {
        self.prompt = prompt
        self._text = text
        self.alignment = alignment
        self.suffix = suffix
    }

    var body: some View {
        HStack(spacing: 6) {
            TextField("", text: $text, prompt: Text(prompt))
                .labelsHidden()
                .multilineTextAlignment(alignment)

            if let suffix {
                Text(suffix)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
    }
}

struct AppSecureField: View {
    let prompt: String
    @Binding var text: String
    var alignment: TextAlignment = .trailing
    var showRevealToggle: Bool = false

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
            .multilineTextAlignment(alignment)

            if showRevealToggle {
                Button {
                    isRevealed.toggle()
                } label: {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                }
                .buttonStyle(.borderless)
                .help(isRevealed ? "Hide password" : "Show password")
            }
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
