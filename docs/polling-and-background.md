# Polling, Background Monitoring & Login Items

## 1. Split Two-Endpoint Polling (While App Is Running)

iNetwork separates lightweight status polling from heavier device/QoS polling to minimize router load:

- **`/goform/getStatus` (~276 B) — Live Refresh (`1s`–`5s`, default `2s`):**
  - Runs continuously in `statusPollingTask` whenever the window is **open** (`isWindowOpen == true`) and the router is supported — across all pages (`Status`, `Devices`, `Wireless`, `Settings`, etc.) and even when another app is focused so the Status speed chart has no gaps.
  - Pauses automatically when minimized (`windowDidMiniaturize`), closed (`windowWillClose`), or when the router is unsupported/offline; resumes immediately on un-minimize or reopen.
- **`/goform/getQos` (~2.2 KB) — Dual-Rate (`qosPollingTask` / `_qosPollingCts`):**
  - **Live Refresh rate (`1s`–`5s`):** Runs only when the window is open (not minimized), the user is on **Devices** or **Saved Devices**, and the router is supported.
  - **Background Check rate (`60s`–`210s`, default `60s`):** Runs whenever not live-polling `getQos` (other tabs, minimized, or closed window) while **New Device Alerts** is ON and the router is supported.
  - **Idle (0 requests):** When **New Device Alerts** is OFF and not on **Devices** / **Saved Devices**.

---

## 2. Post-`⌘Q` Headless Background Monitoring (`SMAppService.agent`)

- Tied strictly to **New Device Alerts** (default `true`), completely independent of **Open at Login**.
- Uses bundled LaunchAgent `Contents/Library/LaunchAgents/com.inetwork.macos.monitor.plist` (`AssociatedBundleIdentifiers: ["com.inetwork.macos"]`) so macOS **System Settings → General → Login Items & Extensions → Allow in the Background** displays **iNetwork** with its real app icon.
- `launchd` invokes `iNetwork --background-check` every `30s` (`StartInterval: 30`, so all 30s-step intervals `60s`–`210s` fire on time). `INetworkEntryPoint.main()` intercepts `--background-check` **before** calling `INetworkApp.main()` / initializing `NSApplication`, so macOS never connects to WindowServer or flashes a transient Dock icon:
  1. Exits immediately if another instance of the main GUI app is already running (checked by PID via `NSRunningApplication`), or if **New Device Alerts** is OFF.
  2. Checks `lastBackgroundCheckAt` against the user's configured **Background Check Interval** (`60s`–`210s`, default `60s`); exits without making any network request if the interval hasn't elapsed.
  3. Detects the active gateway, calls `fetchQos()`, compares against SwiftData `KnownDevice`s, sends a macOS notification for any new untrusted device, and exits (~100ms).
- **Runs after Mac restart even if Open at Login is OFF**, because `launchd` automatically starts registered LaunchAgents at login.

---

## 3. System Settings Approval Sync (`Allow in the Background`)

- If the user turns **iNetwork** OFF under **macOS System Settings → General → Login Items & Extensions → Allow in the Background**, `SMAppService.agent.status` becomes `.requiresApproval`.
- `NetworkStore.syncBackgroundApprovalStatus()` (triggered on launch, `applicationDidBecomeActive`, and Settings appearance) detects `.requiresApproval` and automatically flips **New Device Alerts** OFF without unregistering the agent (keeping the entry visible in System Settings).
- If the user turns it back ON in System Settings, **New Device Alerts** automatically flips back ON.
- Because macOS blocks apps from programmatically re-enabling `.requiresApproval`, trying to toggle **New Device Alerts** ON inside iNetwork while blocked shows an inline orange warning with an **Open Login Items** button (hidden by default otherwise).

---

## 4. Open at Login (`SMAppService.mainApp`)

- Managed by `LaunchAtLoginService` in [background-monitor-service.swift](../apps/macos/sources/inetwork/services/background-monitor-service.swift).
- Registered once on first launch (`hasInitializedLaunchAtLogin` in `UserDefaults`) so new installs default to ON and trigger macOS's standard Login Item notification, while respecting the user's choice if they later turn it OFF in iNetwork Settings or macOS System Settings.
- Controls launching the visible GUI window on Mac startup/restart; turning it OFF does **not** disable background New Device Alerts.

---

## 5. Windows 11 Background Monitoring, Notifications & Startup Apps

- **Headless Post-Close & Reboot Monitoring (`BackgroundMonitorService`):**
  - Tied strictly to **New Device Alerts** (default `true`, single master switch inside iNetwork Settings), completely independent of **Open at Login**.
  - Registers a hidden per-user Windows Task Scheduler task (`iNetwork Background Monitor`) with `LogonTrigger` + `TimeTrigger` repeating every `1 minute` (`PT1M`), with `DisallowStartIfOnBatteries = false` and `StopIfGoingOnBatteries = false` so laptop battery power never blocks checks.
  - `Program.Main` intercepts `--background-check` **before** WinUI / XAML initializes (0 window, 0 taskbar flash, no system tray icon, 0 MB RAM between checks):
    1. Exits immediately if the GUI instance mutex (`Local\iNetwork.GuiInstance`) is held, or if **New Device Alerts** is OFF.
    2. Checks `LastBackgroundCheckUnixSeconds` against the user's configured **Background Check Interval** (`60s`–`210s`, default `60s`); exits without making any network request if the interval hasn't elapsed.
    3. Detects the active gateway, skips cached unsupported/hotspot gateways, loads any saved password from Windows Credential Manager (`CredentialStore`), calls `FetchQosAsync()`, compares against `devices.json` (guarded by `Local\iNetwork.StoreLock` + atomic writes), delivers native Windows 11 Toast notifications (`AppNotificationManager`) for new untrusted devices, and exits.
- **Open at Login (`LaunchAtLoginService`):**
  - Managed via `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` (`iNetwork`, or `iNetwork Dev` in Debug builds) and two-way synced with `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run` (**Windows Settings → Apps → Startup** and **Task Manager → Startup apps**).
  - Registered once on first launch (`HasInitializedLaunchAtLogin` in `settings.json`); turning it OFF does **not** disable background New Device Alerts.
- **Dev Build Isolation:** Windows `Debug` builds use separate runtime names (`Local\iNetworkDev.GuiInstance`, `iNetwork Dev`, and `iNetwork Dev Background Monitor`) so dev builds can run side-by-side with an installed release build without colliding.
