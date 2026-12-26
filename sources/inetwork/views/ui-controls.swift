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

private final class MenuActionCoordinator<Option: Hashable>: NSObject {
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

private struct AnchorCaptureView: NSViewRepresentable {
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
