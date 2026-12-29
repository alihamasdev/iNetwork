import AppKit
import SwiftData
import SwiftUI

/// AppKit-owned macOS window with native NSSplitViewController sidebar and unified NSToolbar.
/// native NSSplitViewController sidebar (non-collapsible, zero black border),
/// unified NSToolbar with native Liquid Glass `< | >` navigation, always-visible title,
/// native circular expandable NSSearchToolbarItem, and native NSMenuToolbarItem Sort pill.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate, NSToolbarDelegate, NSSearchFieldDelegate {
    private let store: NetworkStore
    private let container: ModelContainer
    let navModel = NavigationModel()

    private(set) var window: NSWindow?
    private var split: NSSplitViewController?
    private var navigationGroup: NSToolbarItemGroup?
    private var headingLabel: NSTextField?
    private var searchToolbarItem: NSSearchToolbarItem?
    private var remoteAccessSwitch: NSSwitch?
    private var isSearchingDevices = false
    private var searchOpenedAt: Date = .distantPast

    private let separatorID = NSToolbarItem.Identifier("iNetworkSeparator")
    private let navigationID = NSToolbarItem.Identifier("iNetworkNavigation")
    private let headingID = NSToolbarItem.Identifier("iNetworkHeading")
    private let searchButtonID = NSToolbarItem.Identifier("iNetworkSearchButton")
    private let searchFieldID = NSToolbarItem.Identifier("iNetworkSearchField")
    private let savedDevicesID = NSToolbarItem.Identifier("iNetworkSavedDevices")
    private let addStaticIPID = NSToolbarItem.Identifier("iNetworkAddStaticIP")
    private let addPortForwardingID = NSToolbarItem.Identifier("iNetworkAddPortForwarding")
    private let remoteAccessToggleID = NSToolbarItem.Identifier("iNetworkRemoteAccessToggle")

    init(store: NetworkStore, container: ModelContainer) {
        self.store = store
        self.container = container
        super.init()
        navModel.onChange = { [weak self] in
            self?.syncToolbarAndStore()
        }
        store.onAppearanceChange = { [weak self] appearance in
            self?.applyAppearance(appearance)
        }
        store.onStaticIPCountChange = { [weak self] in
            self?.syncToolbarAndStore()
        }
        store.onPortForwardingCountChange = { [weak self] in
            self?.syncToolbarAndStore()
        }
        store.onRemoteAccessStateChange = { [weak self] in
            self?.syncToolbarAndStore()
        }
    }

    func show() {
        if window == nil {
            buildWindow()
        }
        guard let window else { return }
        applyAppearance(store.appearance)
        syncToolbarAndStore()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        store.setWindowOpen(true)
    }

    func openSettings() {
        show()
        navModel.navigate(to: .settings)
    }

    func applyAppearance(_ appearance: AppAppearance) {
        window?.appearance = appearance.nsAppearance
        NSApp.appearance = appearance.nsAppearance
    }

    private func buildWindow() {
        let sidebarView = SidebarView(navModel: navModel)
            .environment(store)
            .modelContainer(container)

        let detailView = MainDetailView(navModel: navModel)
            .environment(store)
            .modelContainer(container)

        let sidebarVC = NSHostingController(rootView: sidebarView)
        let detailVC = NSHostingController(rootView: detailView)
        sidebarVC.sizingOptions = []
        detailVC.sizingOptions = []

        let splitVC = NSSplitViewController()
        let sideItem = NSSplitViewItem(sidebarWithViewController: sidebarVC)
        sideItem.minimumThickness = 224
        sideItem.maximumThickness = 224
        sideItem.canCollapse = false
        splitVC.addSplitViewItem(sideItem)

        let detailItem = NSSplitViewItem(viewController: detailVC)
        detailItem.minimumThickness = 800
        splitVC.addSplitViewItem(detailItem)
        self.split = splitVC

        let fixedWidth: CGFloat = 1024
        let initialSize = NSSize(width: fixedWidth, height: 768)
        let win = NSWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.contentViewController = splitVC
        win.title = navModel.selection.rawValue
        win.titleVisibility = .hidden
        win.toolbarStyle = .unified
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.tabbingMode = .disallowed
        // Disable full-screen mode so the green button shows '+' and zooms vertically to full screen height
        win.collectionBehavior = [.fullScreenNone]

        let toolbar = NSToolbar(identifier: "iNetworkMainToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        win.toolbar = toolbar

        // Fixed width (non-resizable horizontally), freely resizable vertically — matching macOS System Settings
        win.contentMinSize = NSSize(width: fixedWidth, height: 768)
        win.contentMaxSize = NSSize(width: fixedWidth, height: .greatestFiniteMagnitude)
        win.setContentSize(initialSize)
        win.center()
        splitVC.splitView.setPosition(224, ofDividerAt: 0)

        self.window = win
    }

    private var currentSearchText: String {
        get {
            switch navModel.selection {
            case .currentUsage: navModel.currentUsageSearchText
            case .savedDevices: navModel.savedDeviceSearchText
            case .staticIP: navModel.staticIPSearchText
            case .portForwarding: navModel.portForwardingSearchText
            default: navModel.deviceSearchText
            }
        }
        set {
            switch navModel.selection {
            case .currentUsage: navModel.currentUsageSearchText = newValue
            case .savedDevices: navModel.savedDeviceSearchText = newValue
            case .staticIP: navModel.staticIPSearchText = newValue
            case .portForwarding: navModel.portForwardingSearchText = newValue
            default: navModel.deviceSearchText = newValue
            }
        }
    }

    private var currentSearchPlaceholder: String {
        switch navModel.selection {
        case .currentUsage: "Search apps"
        case .staticIP: "Search reservations"
        case .portForwarding: "Search rules"
        default: "Search devices"
        }
    }

    private func syncToolbarAndStore() {
        let route = navModel.selection
        window?.title = route.rawValue
        headingLabel?.stringValue = route.rawValue
        navigationGroup?.subitems.first?.isEnabled = navModel.canGoBack
        navigationGroup?.subitems.last?.isEnabled = navModel.canGoForward
        store.setActiveDestination(route)

        guard let toolbar = window?.toolbar else { return }

        let showSearchControls = (route == .devices || route == .currentUsage || route == .savedDevices || route == .staticIP || route == .portForwarding)
        let showSavedDevices = (route == .devices)
        let showAddStaticIP = (route == .staticIP) && (store.staticIPReservations.count < NetworkStore.maxStaticIPReservations)
        let showAddPortForwarding = (route == .portForwarding) && (store.portForwardingRules.count < NetworkStore.maxPortForwardingRules)
        let showRemoteAccessToggle = (route == .remoteAccess) && (store.compatibility == .supportedTenda)

        isSearchingDevices = false
        if !showSearchControls {
            searchToolbarItem = nil
        }

        let showSearchField = showSearchControls && !currentSearchText.isEmpty
        let showSearchButton = showSearchControls && !showSearchField

        var desiredTrailing: [NSToolbarItem.Identifier] = []
        if showSearchButton { desiredTrailing.append(searchButtonID) }
        if showSearchField { desiredTrailing.append(searchFieldID) }
        if showSavedDevices { desiredTrailing.append(savedDevicesID) }
        if showAddStaticIP { desiredTrailing.append(addStaticIPID) }
        if showAddPortForwarding { desiredTrailing.append(addPortForwardingID) }
        if showRemoteAccessToggle { desiredTrailing.append(remoteAccessToggleID) }

        let trailingPool: Set<NSToolbarItem.Identifier> = [
            searchButtonID, searchFieldID, savedDevicesID, addStaticIPID, addPortForwardingID, remoteAccessToggleID
        ]
        let currentTrailing = toolbar.items.map(\.itemIdentifier).filter { trailingPool.contains($0) }
        if currentTrailing != desiredTrailing {
            for idx in stride(from: toolbar.items.count - 1, through: 0, by: -1) {
                if trailingPool.contains(toolbar.items[idx].itemIdentifier) {
                    toolbar.removeItem(at: idx)
                }
            }
            for id in desiredTrailing {
                toolbar.insertItem(withItemIdentifier: id, at: toolbar.items.count)
            }
        }

        if showSearchField {
            searchToolbarItem?.searchField.stringValue = currentSearchText
            searchToolbarItem?.searchField.placeholderString = currentSearchPlaceholder
        }

        if showRemoteAccessToggle, let toggle = remoteAccessSwitch {
            let isOn = store.remoteAccessSettings?.isEnabled ?? false
            toggle.state = isOn ? .on : .off
            toggle.isEnabled = store.remoteAccessSettings != nil
        }
    }

    // MARK: - NSToolbarDelegate

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [separatorID, navigationID, headingID, .flexibleSpace]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [separatorID, navigationID, headingID, .flexibleSpace, searchButtonID, searchFieldID, savedDevicesID, addStaticIPID, addPortForwardingID, remoteAccessToggleID]
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier id: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        if id == separatorID, let split {
            return NSTrackingSeparatorToolbarItem(identifier: id, splitView: split.splitView, dividerIndex: 0)
        }

        if id == navigationID {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            let back = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Back")?.withSymbolConfiguration(config) ?? NSImage()
            let forward = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Forward")?.withSymbolConfiguration(config) ?? NSImage()
            let group = NSToolbarItemGroup(
                itemIdentifier: id,
                images: [back, forward],
                selectionMode: .momentary,
                labels: ["Back", "Forward"],
                target: self,
                action: #selector(navigateClicked(_:))
            )
            group.isNavigational = true
            group.controlRepresentation = .expanded
            group.autovalidates = false
            group.subitems.first?.isEnabled = navModel.canGoBack
            group.subitems.last?.isEnabled = navModel.canGoForward
            navigationGroup = group
            return group
        }

        if id == headingID {
            let label = NSTextField(labelWithString: navModel.selection.rawValue)
            label.font = .systemFont(ofSize: 15, weight: .semibold)
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false

            let container = NSView()
            container.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
                label.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                container.heightAnchor.constraint(equalTo: label.heightAnchor)
            ])

            let item = NSToolbarItem(itemIdentifier: id)
            item.view = container
            item.isBordered = false
            headingLabel = label
            return item
        }

        if id == searchButtonID {
            let item = NSToolbarItem(itemIdentifier: id)
            item.label = "Search"
            item.toolTip = "Search devices"
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            item.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search")?.withSymbolConfiguration(config)
            item.target = self
            item.action = #selector(openSearch(_:))
            item.isBordered = true
            item.visibilityPriority = .high
            return item
        }

        if id == searchFieldID {
            let field = NSSearchField()
            field.placeholderString = currentSearchPlaceholder
            field.focusRingType = .none
            field.font = .systemFont(ofSize: 13)
            field.sendsSearchStringImmediately = true
            field.sendsWholeSearchString = false
            field.delegate = self
            field.target = self
            field.action = #selector(searchChanged(_:))
            field.stringValue = currentSearchText

            let item = NSSearchToolbarItem(itemIdentifier: id)
            item.searchField = field
            item.preferredWidthForSearchField = 210
            item.resignsFirstResponderWithCancel = true
            item.label = "Search"
            item.visibilityPriority = .high
            searchToolbarItem = item
            return item
        }

        if id == savedDevicesID {
            let item = NSToolbarItem(itemIdentifier: id)
            item.label = "Saved Devices"
            item.title = "Saved Devices"
            item.toolTip = "Saved Devices"
            item.target = self
            item.action = #selector(openSavedDevices(_:))
            item.isBordered = true
            item.visibilityPriority = .high
            return item
        }

        if id == addStaticIPID {
            let item = NSToolbarItem(itemIdentifier: id)
            item.label = "Add Static IP"
            item.toolTip = "Add Static IP"
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            item.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "Add Static IP")?.withSymbolConfiguration(config)
            item.target = self
            item.action = #selector(addStaticIPClicked(_:))
            item.isBordered = true
            return item
        }

        if id == addPortForwardingID {
            let item = NSToolbarItem(itemIdentifier: id)
            item.label = "Add Port Forwarding"
            item.toolTip = "Add Port Forwarding"
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            item.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "Add Port Forwarding")?.withSymbolConfiguration(config)
            item.target = self
            item.action = #selector(addPortForwardingClicked(_:))
            item.isBordered = true
            return item
        }

        if id == remoteAccessToggleID {
            let toggle = NSSwitch()
            toggle.controlSize = .small
            toggle.state = (store.remoteAccessSettings?.isEnabled ?? false) ? .on : .off
            toggle.isEnabled = store.remoteAccessSettings != nil
            toggle.target = self
            toggle.action = #selector(remoteAccessToggled(_:))
            toggle.translatesAutoresizingMaskIntoConstraints = false

            let container = NSView()
            container.addSubview(toggle)
            NSLayoutConstraint.activate([
                toggle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 4),
                toggle.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -4),
                toggle.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                container.heightAnchor.constraint(greaterThanOrEqualTo: toggle.heightAnchor)
            ])

            let item = NSToolbarItem(itemIdentifier: id)
            item.label = "Remote Access"
            item.toolTip = "Enable or disable remote access"
            item.view = container
            item.isBordered = false
            remoteAccessSwitch = toggle
            return item
        }

        return nil
    }

    // MARK: - Actions

    @objc private func navigateClicked(_ sender: NSToolbarItemGroup) {
        if sender.selectedIndex == 0 {
            navModel.goBack()
        } else {
            navModel.goForward()
        }
    }

    @objc private func addStaticIPClicked(_ sender: Any?) {
        navModel.isPresentingAddStaticIP = true
    }

    @objc private func addPortForwardingClicked(_ sender: Any?) {
        navModel.isPresentingAddPortForwarding = true
    }

    @objc private func remoteAccessToggled(_ sender: NSSwitch) {
        let isEnabled = (sender.state == .on)
        Task {
            await store.toggleRemoteAccess(isEnabled: isEnabled)
        }
    }

    @objc private func openSavedDevices(_ sender: Any?) {
        navModel.navigate(to: .savedDevices)
    }

    @objc private func openSearch(_ sender: Any?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let toolbar = self.window?.toolbar else { return }
            self.isSearchingDevices = true
            self.searchOpenedAt = .now
            if let idx = toolbar.items.firstIndex(where: { $0.itemIdentifier == self.searchButtonID }) {
                toolbar.removeItem(at: idx)
                toolbar.insertItem(withItemIdentifier: self.searchFieldID, at: idx)
            }
            self.window?.contentView?.superview?.layoutSubtreeIfNeeded()
            if let item = self.searchToolbarItem {
                item.beginSearchInteraction()
                self.window?.makeFirstResponder(item.searchField)
            }
        }
    }

    @objc private func searchChanged(_ sender: NSSearchField) {
        currentSearchText = sender.stringValue
    }

    func controlTextDidChange(_ notification: Notification) {
        if let field = notification.object as? NSSearchField {
            currentSearchText = field.stringValue
        }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard Date.now.timeIntervalSince(searchOpenedAt) > 0.35 else { return }
        if currentSearchText.isEmpty, isSearchingDevices,
           let toolbar = window?.toolbar,
           let idx = toolbar.items.firstIndex(where: { $0.itemIdentifier == searchFieldID }) {
            isSearchingDevices = false
            searchToolbarItem = nil
            toolbar.removeItem(at: idx)
            toolbar.insertItem(withItemIdentifier: searchButtonID, at: idx)
        }
    }

    // MARK: - NSWindowDelegate

    func windowDidMiniaturize(_ notification: Notification) {
        store.setWindowOpen(false)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        store.setWindowOpen(true)
    }

    func windowWillClose(_ notification: Notification) {
        store.setWindowOpen(false)
    }
}
