# iNetwork — UI Components Reference

Reference for all reusable UI components namespaced under `enum UI` in [ui-controls.swift](../sources/inetwork/views/ui-controls.swift).

> **User Toggle (`@AppStorage("useLiquidGlassControls")`)**: On macOS 26+, **Settings → Liquid Glass Controls** (default `true`) lets users toggle Liquid Glass on or off for **buttons**, **inputs**, and **selects** only (switching them to the macOS 15 fallback styling when off). The window header/toolbar, native switches, and `UI.GlassTrack` always remain native.

---

## 1. `UI.Button`

Unified button component with Liquid Glass styling on macOS 26+ and native macOS 15 fallbacks. Supports both plain text titles and custom `@ViewBuilder` labels (e.g., icon buttons).

### Variants (`UI.Button.Variant`)

| Variant | Default | macOS 26+ (Liquid Glass) | macOS 15 Fallback | Typical Use |
| :--- | :---: | :--- | :--- | :--- |
| `.glass` | Yes | `.buttonStyle(.glass)` + `.buttonBorderShape(.capsule)` | `.buttonStyle(.bordered)` + `.buttonBorderShape(.capsule)` | Cancel, Retry, Unblock, Browse…, Quit, Check Again |
| `.prominent` | — | `.buttonStyle(.glassProminent)` + `.buttonBorderShape(.capsule)` | `.buttonStyle(.borderedProminent)` + `.buttonBorderShape(.capsule)` | Save, Connect, Backup, Restore, Export |
| `.destructive` | — | Translucent red-tinted `.glassEffect` capsule + red text | Soft red capsule + red text | Remove, Reboot, Reset |
| `.ghost` | — | Transparent at rest; `.glassEffect` capsule on hover | Transparent at rest; subtle fill on hover | Low-emphasis inline actions |

### Props

| Prop | Type | Default | Notes |
| :--- | :--- | :--- | :--- |
| `variant` | `UI.Button.Variant` | `.glass` | Visual style |
| `size` | `UI.Size` | `.regular` | `.regular` (form/dialog) or `.small` (table rows / inline) |
| `isBusy` | `Bool` | `false` | Swaps label for a `ProgressView` without changing button width |
| `isDisabled` | `Bool` | `false` | Disables interaction |
| `minWidth` | `CGFloat?` | `nil` | Optional minimum width (e.g. `74` in Administration) |

```swift
UI.Button("Cancel") { dismiss() }
UI.Button("Save", variant: .prominent, isBusy: isSaving, isDisabled: !canSave) { save() }
UI.Button("Remove", variant: .destructive, size: .small, isBusy: isRemoving) { remove() }
UI.Button("More", variant: .ghost, size: .small) { openMore() }
```

---

## 2. `UI.Input`

Unified Liquid Glass capsule input supporting plain text, password reveal, copyable read-only values, fixed prefixes, and trailing suffixes.

### Surface Variants (`UI.SurfaceVariant`)

| Variant | Default | macOS 26+ (Liquid Glass) | macOS 15 Fallback |
| :--- | :---: | :--- | :--- |
| `.glass` | Yes | Always-visible `.glassEffect(.regular.interactive(), in: .capsule)` | Subtle capsule fill (`Color.primary.opacity(0.08)`) |
| `.ghost` | — | Transparent at rest; Liquid Glass capsule on hover or focus | Transparent at rest; subtle capsule fill on hover or focus |

### Functional Kinds (`UI.Input.Kind`)

| Kind | Default | Behavior | Typical Use |
| :--- | :---: | :--- | :--- |
| `.text` | Yes | Editable text field; supports optional `prefix`, `suffix`, `digitsOnlyMaxLength`, and `onSubmit` | SSID, IP/DNS fields, Port, Device Model, Static IP octet |
| `.password` | — | `SecureField` / `TextField` toggle with an inset vertical separator and right-side eye icon (`eye` / `eye.slash`) | Wi-Fi Password, ISP Password, Router Admin Password |
| `.copyable` | — | Read-only selectable text with an inset vertical separator and right-side copy icon (`doc.on.doc` → green `checkmark`) | Remote Access URL |

### Props

| Prop | Type | Default | Notes |
| :--- | :--- | :--- | :--- |
| `kind` | `UI.Input.Kind` | `.text` | Functional behavior |
| `variant` | `UI.SurfaceVariant` | `.glass` | `.glass` (always visible) or `.ghost` (hover/focus only) |
| `alignment` | `TextAlignment` | `.leading` | Text alignment inside the capsule |
| `prefix` | `String?` | `nil` | Fixed non-editable leading text (e.g. `"192.168.0."`) |
| `suffix` | `String?` | `nil` | Trailing unit text (e.g. `"KB/s"`) |
| `font` | `Font` | `.system(size: 13)` | Custom font (e.g. `.monospacedDigit()`) |
| `digitsOnlyMaxLength` | `Int?` | `nil` | Restricts input to numeric digits up to `N` characters |
| `onSubmit` | `(() -> Void)?` | `nil` | Triggered on Return key |

```swift
UI.Input("SSID", text: $ssid)
UI.Input("Password", text: $password, kind: .password)
UI.Input(copyableText: "http://203.0.113.10:8080")
UI.Input("100", text: $octet, prefix: "192.168.0.", digitsOnlyMaxLength: 3)
```

---

## 3. Select Components (`UI.Select`, `UI.ManualSelect`, `UI.PrefixedManualSelect`)

All three select components share `UI.SurfaceVariant` (`.glass` default / `.ghost` hover-only) and use an inline `Picker` inside a floating `Menu` so the active item displays macOS’s native checkmark (`✓`) without shifting row heights.

### Surface Variants (`UI.SurfaceVariant`)

| Variant | Default | macOS 26+ (Liquid Glass) | macOS 15 Fallback |
| :--- | :---: | :--- | :--- |
| `.glass` | Yes | Always-visible `.glassEffect(.regular.interactive(), in: .capsule)` | Subtle capsule fill (`Color.primary.opacity(0.08)`) |
| `.ghost` | — | Transparent at rest; Liquid Glass capsule on hover (always visible while typing in manual mode) | Transparent at rest; subtle capsule fill on hover |

### Functional Variants

| Component | Behavior | Props Highlights | Typical Use |
| :--- | :--- | :--- | :--- |
| **`UI.Select<Option>`** | Predefined options list with optional SF Symbols and native active checkmark | `options: [UI.SelectOption<Option>]`, `selection`, `variant`, `size` | Security Mode, Channel, Protocol, Connection Type, Refresh Intervals, Device Category |
| **`UI.ManualSelect`** | Predefined integer presets + **Manual…** option that switches inline into a numeric Liquid Glass input with optional `suffix` and apply checkmark | `presets`, `value`, `variant`, `size`, `suffix`, `minValue`, `maxValue`, `displayValueOnly`, `dimmedWhenUnset` | Port Forwarding Internal/External Ports, Speed Limits |
| **`UI.PrefixedManualSelect`** | Predefined string options + **Manual…** option that switches inline into a fixed-prefix numeric input (e.g. `192.168.0.` + editable octet) with a trailing device picker menu | `prefix`, `options`, `suffixText`, `placeholder`, `maxDigits`, `variant` | Add Port Forwarding → Internal IP |
| **`UI.BandwidthLimitSelect`** | Convenience wrapper over `UI.ManualSelect` formatted with `SpeedUnit` (`Mixed` / `KB/s` / `Mb/s`) | `activeLimitKBps`, `presetsKBps`, `unit`, `variant`, `size`, `dimWhenUnlimited` | Devices table, Saved Devices table, Edit Device sheet |

```swift
UI.Select("Security Mode", options: securityOptions, selection: $securityMode)
UI.ManualSelect(presets: portPresets, value: $port, minValue: 1, maxValue: 65535, displayValueOnly: true)
UI.PrefixedManualSelect(prefix: "192.168.0.", options: deviceIPOptions, suffixText: $hostOctet)
UI.BandwidthLimitSelect(activeLimitKBps: limit, presetsKBps: AppConfig.speedLimitPresetsKBps, unit: store.speedUnit, dimWhenUnlimited: false) { newLimit in ... }
```

---

## 4. Other Shared Controls

| Component | Purpose | macOS 26+ / 27+ | macOS 15 Fallback |
| :--- | :--- | :--- | :--- |
| **`UI.GlassTrack`** | Segmented pill switcher (Speed Unit, Remote Access mode) | Native `.pickerStyle(.tabs)` + `.controlSize(.large)` + `.buttonBorderShape(.capsule)` (macOS 27+) | Native `.pickerStyle(.segmented)` |
| **`UI.SettingsRow`** | Standard form row: title + optional detail description on the left, trailing control on the right | Same | Same |
| **`UI.SortableColumnHeader`** | Single-click native SwiftUI `Menu` table column header (`Ascending Order` / `Descending Order`) with native active checkmark | Same | Same |
| **`UI.CopyableField`** | Selectable monospaced text with optional leading pin icon (Devices / Saved Devices IPs & MACs) | Same | Same |
| **`StaticIPOctetField`** | Convenience wrapper over `UI.Input` with fixed 3-octet IP prefix and 3-digit numeric filter | Liquid Glass capsule | Subtle capsule fill |
