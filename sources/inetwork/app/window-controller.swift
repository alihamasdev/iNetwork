import AppKit
import SwiftData
import SwiftUI

/// AppKit-owned macOS window with native NSSplitViewController sidebar and unified NSToolbar.
/// native NSSplitViewController sidebar (non-collapsible, zero black border),
/// unified NSToolbar with native Liquid Glass `< | >` navigation, always-visible title,
/// native circular expandable NSSearchToolbarItem, and native NSMenuToolbarItem Sort pill.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate, NSToolbarDelegate, NSSearchFieldDelegate, NSMenuDelegate {
    private let store: NetworkStore
    private let container: ModelContainer
    let navModel = NavigationModel()

    private(set) var window: NSWindow?
    private var split: NSSplitViewController?
    private var navigationGroup: NSToolbarItemGroup?
    private var headingLabel: NSTextField?
    private var sortMenuItem: NSMenuToolbarItem?
    private var searchToolbarItem: NSSearchToolbarItem?
    private var isSearchingDevices = false
    private var searchOpenedAt: Date = .distantPast

    private let separatorID = NSToolbarItem.Identifier("iNetworkSeparator")
    private let navigationID = NSToolbarItem.Identifier("iNetworkNavigation")
    private let headingID = NSToolbarItem.Identifier("iNetworkHeading")
    private let searchButtonID = NSToolbarItem.Identifier("iNetworkSearchButton")
    private let searchFieldID = NSToolbarItem.Identifier("iNetworkSearchField")
    private let sortID = NSToolbarItem.Identifier("iNetworkSort")
    private let refreshID = NSToolbarItem.Identifier("iNetworkRefresh")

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
            navModel.selection == .savedDevices ? navModel.savedDeviceSearchText : navModel.deviceSearchText
        }
        set {
            if navModel.selection == .savedDevices {
                navModel.savedDeviceSearchText = newValue
            } else {
                navModel.deviceSearchText = newValue
            }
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

        let showSearchControls = (route == .devices || route == .savedDevices)
        let showSort = (route == .devices)
        let showRefresh = (route == .status)

        isSearchingDevices = false
        if !showSearchControls {
            searchToolbarItem = nil
        }

        let showSearchField = showSearchControls && !currentSearchText.isEmpty
        let showSearchButton = showSearchControls && !showSearchField

        syncToolbarItem(searchButtonID, in: toolbar, visible: showSearchButton)
        syncToolbarItem(searchFieldID, in: toolbar, visible: showSearchField)
        syncToolbarItem(sortID, in: toolbar, visible: showSort)
        syncToolbarItem(refreshID, in: toolbar, visible: showRefresh)

        if showSearchField {
            searchToolbarItem?.searchField.stringValue = currentSearchText
        }

        if showSort {
            updateSortMenu()
        }
    }

    private func syncToolbarItem(_ id: NSToolbarItem.Identifier, in toolbar: NSToolbar, visible: Bool) {
        let existingIndex = toolbar.items.firstIndex(where: { $0.itemIdentifier == id })
        if visible && existingIndex == nil {
            toolbar.insertItem(withItemIdentifier: id, at: toolbar.items.count)
        } else if !visible, let idx = existingIndex {
            toolbar.removeItem(at: idx)
        }
    }

    private func updateSortMenu() {
        guard let sortMenuItem else { return }
        sortMenuItem.title = store.deviceSortMode.rawValue
        let menu = NSMenu()
        menu.delegate = self
        for mode in DeviceSortMode.allCases {
            let item = NSMenuItem(title: mode.rawValue, action: #selector(selectSortMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (mode == store.deviceSortMode) ? .on : .off
            menu.addItem(item)
        }
        sortMenuItem.menu = menu
    }

    // MARK: - NSToolbarDelegate

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [separatorID, navigationID, headingID, .flexibleSpace, refreshID]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [separatorID, navigationID, headingID, .flexibleSpace, searchButtonID, searchFieldID, sortID, refreshID]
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
            field.placeholderString = "Search devices"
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

        if id == sortID {
            let item = NSMenuToolbarItem(itemIdentifier: id)
            item.label = "Sort"
            item.title = store.deviceSortMode.rawValue
            item.isBordered = true
            item.showsIndicator = true
            item.autovalidates = false
            item.visibilityPriority = .high
            sortMenuItem = item
            updateSortMenu()
            return item
        }

        if id == refreshID {
            let item = NSToolbarItem(itemIdentifier: id)
            item.label = "Refresh"
            item.toolTip = "Refresh"
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            item.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh")?.withSymbolConfiguration(config)
            item.target = self
            item.action = #selector(refreshClicked(_:))
            item.isBordered = true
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

    @objc private func refreshClicked(_ sender: Any?) {
        Task { await store.refreshNow() }
    }

    @objc private func selectSortMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = DeviceSortMode(rawValue: raw) else { return }
        store.deviceSortMode = mode
        updateSortMenu()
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

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === sortMenuItem?.menu else { return }
        menu.cancelTrackingWithoutAnimation()
        DispatchQueue.main.async { [weak self] in
            self?.presentSpacedSortMenu()
        }
    }

    private func presentSpacedSortMenu() {
        guard let button = findSortToolbarButton(in: window?.contentView?.superview) else { return }
        let menu = NSMenu()
        for mode in DeviceSortMode.allCases {
            let item = NSMenuItem(title: mode.rawValue, action: #selector(selectSortMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (mode == store.deviceSortMode) ? .on : .off
            menu.addItem(item)
        }
        // Clean 6pt gap below the Sort glass pill so the dropdown never collides with the button
        let origin = NSPoint(x: 0, y: button.bounds.height + 6)
        menu.popUp(positioning: nil, at: origin, in: button)
    }

    private func findSortToolbarButton(in view: NSView?) -> NSButton? {
        guard let view else { return nil }
        if let btn = view as? NSButton, btn.title == store.deviceSortMode.rawValue {
            return btn
        }
        for sub in view.subviews {
            if let found = findSortToolbarButton(in: sub) { return found }
        }
        return nil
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
