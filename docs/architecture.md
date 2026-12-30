# iNetwork — Architecture Overview

## 1. Product Overview

- **What it is:** A 100% native macOS desktop app (Swift 6.2 with Approachable Concurrency / `defaultIsolation(MainActor.self)`, AppKit + SwiftUI, SwiftData, Swift Charts) that replaces the Tenda router web admin panel (`192.168.0.1`) and combines Tenda's real hardware controls (speed limiting, blocking, wireless, WAN, static IPs, port forwarding, remote access, administration) with persistent device intelligence (permanent custom names, vendor/model inference, trusted device tracking).
- **Primary Problem Solved:** Tenda routers lose custom device renames over time (volatile NVRAM / DHCP resets / MAC randomization). iNetwork keeps a persistent local `SwiftData` database keyed by normalized MAC address as the single source of truth, and silently auto-restores saved names and speed limits back to Tenda whenever the router forgets them.
- **Router Focus:** Built Tenda-first (**Tenda F3**) via a pluggable `RouterAdapter` protocol.

---

## 2. File-by-File Breakdown

### App Entry & Window Chrome (`sources/inetwork/app/`)
- **`inetwork-app.swift`**: `@main` entry point using `@NSApplicationDelegateAdaptor(AppDelegate.self)`. Initializes the shared `SwiftData` `ModelContainer` (`KnownDevice`, `SpeedSample`, `NetworkEvent`), creates `NetworkStore`, syncs `BackgroundMonitorService` and `LaunchAtLoginService`, and launches `MainWindowController`. No `MenuBarExtra`.
- **`window-controller.swift`**: AppKit-owned `NSWindow` + `NSSplitViewController` + `NSToolbar`:
  - `styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]`, `titleVisibility = .hidden`, `toolbarStyle = .unified`.
  - Fixed window width (`984pt`), vertically resizable (`minHeight: 520` → unlimited), `collectionBehavior = [.fullScreenNone]` with vertical `+` zoom (matches macOS System Settings).
  - Fixed, non-collapsible sidebar (`210pt`).
  - Unified `NSToolbar` with `NSTrackingSeparatorToolbarItem`, native Liquid Glass `< | >` navigation group, always-visible `15pt semibold` page title, collapsible circular Search button / `NSSearchToolbarItem` on searchable routes (`Devices`, `Current Usage`, `Saved Devices`, `Static IP`, `Port Forwarding`), trailing action buttons (`Saved Devices`, `+` Add Static IP, `+` Add Port Forwarding), and trailing `NSSwitch` on **Remote Access**.
- **`app-config.swift`**: `nonisolated` constants (`defaultRouterHost`, `tendaUnlimitedKBps = 38528`, `speedLimitPresetsKBps = [64, 128, 256, 512, 1024]`, polling defaults) and `NetworkFormatting` helpers (MAC normalization, randomized-MAC bit check, speed/limit/uptime formatting).

### Data Models (`sources/inetwork/models/`)
- **`known-device.swift`**: `@Model final class KnownDevice` keyed by unique normalized `macAddress`. Stores `customName`, `lastRouterHostname`, `lastIPAddress`, `vendorName`, `categoryRaw`, `deviceModel`, `isTrusted`, `savedDownloadLimitKBps`, `savedUploadLimitKBps`, `isBlocked`, `firstSeenAt`, `lastSeenAt`.
- **`router-types.swift`**: `Sendable` DTOs (`DeviceCategory`, `LiveDevice`, `RouterOverview`, `RouterSnapshot`, `WifiSettings`, `InternetSettingsSnapshot`, `StaticIPReservation`, `PortForwardingRule`, `RemoteAccessSettings`, `RouterManagementInfo`, `DhcpPoolConfig`, `RouterError`).
- **`speed-sample.swift`** & **`network-event.swift`**: `SwiftData` models for throughput history and network events.

### Services & State (`sources/inetwork/services/`)
- **`router-adapter.swift`**: `RouterAdapter` protocol + `DevicePolicyUpdate` struct so future router models plug in cleanly.
- **`tenda-adapter.swift`**: `actor TendaRouterAdapter` implementing all Tenda F3 HTTP calls, Base64 login auth retry, reused `JSONDecoder()`, and full-list `setQos` serialization.
- **`gateway-discovery-service.swift`**: Runs `/sbin/route -n get default` to read the Mac's active default router IP.
- **`router-fingerprint-service.swift`**: Persistent Gateway MAC cache (`RouterCompatibilityCache`) keyed by router MAC (`/usr/sbin/arp -n`), HTTP + OUI fingerprinting with a reused static `URLSession`, and debounced failure handling to avoid false "Unsupported Router" flashes.
- **`network-store.swift`**: `@Observable @MainActor final class NetworkStore` — coordinates split polling, `NWPathMonitor` gateway tracking, `KnownDevice` reconciliation, optimistic speed limit updates with rollback, auto-restore (30s per-MAC cooldown), Keychain password sync, and System Settings background approval sync.
- **`background-monitor-service.swift`**: `BackgroundMonitorService` (`SMAppService.agent`) and `LaunchAtLoginService` (`SMAppService.mainApp`).
- **`keychain-service.swift`**: Encrypted macOS Keychain storage for optional router admin passwords keyed by router IP.
- **`oui-vendor-service.swift`**: `nonisolated` immutable lookup service loading `resources/oui-vendors.json` to map MAC prefixes to manufacturers, clean up hostnames into readable device models, and infer `DeviceCategory`.
- **`notification-service.swift`**: `UNUserNotificationCenter` wrapper for new untrusted device notifications.
- **`network-diagnostics-service.swift`**: `@concurrent` ARP scanner, Ping probe, and Bonjour/mDNS browser (retained for future repeater discovery & diagnostics).
- **`device-usage-monitor.swift`**: `@Observable @MainActor final class DeviceUsageMonitor` streaming `/usr/bin/nettop` over a PTY with `Synchronization.Mutex`-protected background parser/controller/PID resolver (`proc_pidpath` / `proc_pidinfo`), rolling up helpers & XPC services into `.app` bundles and non-app daemons into **System & Background**.

### Views (`sources/inetwork/views/`)
- **`ui-controls.swift`**: Shared UI kit namespaced under `enum UI` (`UI.Button`, `UI.Input`, `UI.Select`, `UI.ManualSelect`, `UI.PrefixedManualSelect`, `UI.BandwidthLimitSelect`, `UI.GlassTrack`, `UI.SettingsRow`, `UI.SortableColumnHeader`, `UI.CopyableField`). See [ui.md](ui.md).
- **`main-window-view.swift`**: `SidebarView` (grouped primary routes: `[Status, Devices, Current Usage]`, `[Static IP, Port Forwarding, Remote Access]`, `[Wireless, Internet, Administration]`, plus `Settings` pinned at bottom and hidden sub-route `Saved Devices`), `MainDetailView`, **Router Setup Required** sheet, and non-dismissible **Router Password Required** sheet.
- **`dashboard/dashboard-view.swift` & `speed-chart-view.swift`** (**Status**): 3-node topology (**Devices ── Router ── Internet**), 3-column metrics (Attached Devices, Download Speed, Upload Speed), and live Swift Charts throughput graph.
- **`devices/devices-list-view.swift`** (**Devices**): Sortable **Connected** and **Blocked (`X / 10`)** tables, inline speed limit dropdowns, confirmation dialog before blocking, and self-block protection for This Mac.
- **`devices/device-usage-view.swift`** (**Current Usage**): 100% local macOS `nettop` per-app bandwidth table (works offline or on any router/hotspot).
- **`devices/saved-devices-view.swift`** (**Saved Devices**): Hidden route listing all `KnownDevice` records (online, offline, blocked) with inline limits, Edit, Block/Unblock (with confirmation), and Forget (with confirmation).
- **`devices/device-detail-sheet.swift`** (**Edit Device**): Identity, Device category, Trusted toggle, Bandwidth Control (full-opacity `Unlimited`), Static IP reservation with DHCP pool validation, and Hardware Info.
- **`router-settings/static-ip-view.swift`** (**Static IP**): Two-way synced static IP table (max 20) + `AddStaticIPSheet` + shared `DeviceIPAddressCell` & `StaticIPOctetField`.
- **`router-settings/port-forwarding-view.swift`** (**Port Forwarding**): Two-way synced port forwarding table (max 16) + `AddPortForwardingSheet` using `AppPrefixedManualSelect` for Internal IP and `AppManualSelect` for ports.
- **`router-settings/remote-access-view.swift`** (**Remote Access**): Toolbar toggle, public IP detection with copyable `AppInput` URL, CGNAT/Double NAT warning, `Anyone`/`Custom` IP validation, and port `1024`–`65534`.
- **`router-settings/wifi-settings-view.swift`** (**Wireless**): SSID, password, security mode, hide Wi-Fi, channel, bandwidth, and transmit power in two sections with separate Cancel/Save.
- **`router-settings/internet-settings-view.swift`** (**Internet**): Full WAN profile configuration (`PPPoE`, `PPPoE Russia`, `Static IP`, `Dynamic IP`, `PPTP/PPTP Russia`, `L2TP/L2TP Russia`), MTU/segment validation, live 3s Connection Status polling, and MAC Clone support.
- **`router-settings/router-management-view.swift`** (**Administration**): Reboot, Factory Reset, Backup/Restore `.cfg`, Export System Log, Firmware Upgrade `.bin`, and Automatic Maintenance toggle.
- **`router-settings/settings-view.swift`** (**Settings**): Group 1 (**Open at Login**, **Show Static IP Pin**, **Liquid Glass Controls** on macOS 26+, **Speed Unit**; app always follows system appearance); Group 2 (**Monitoring**: **New Device Alerts** synced with macOS Login Items, **Live Refresh Interval**, **Background Check Interval**).

---

## 3. Deferred Roadmap

1. **Wireless Repeating (Multi-Tenda Support):** Auto-discover repeating Tenda routers on the LAN (ARP + OUI) so the user can target a repeater's own IP and adapt controls for Router/WISP vs. AP/Repeater mode.
2. **Per-Device Parental Controls:** Scheduled internet cut-off times and days directly inside `DeviceDetailSheet` (never as a separate sidebar page), backed by `/goform/getParentControl` & `/goform/setParentControl`.
3. **Out of Scope:** Demo Mode and Menu Bar extra (explicitly removed and not to be re-added).
