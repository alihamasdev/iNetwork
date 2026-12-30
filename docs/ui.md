# iNetwork — UI Components Reference

Reference for all reusable UI components in [ui-controls.swift](../sources/inetwork/views/ui-controls.swift).

> **User Toggle (`@AppStorage("useLiquidGlassControls")`)**: On macOS 26+, **Settings → Liquid Glass Controls** (default `true`) lets users toggle Liquid Glass on or off for **buttons**, **inputs**, and **selects** only (switching them to the macOS 15 fallback styling when off). The window header/toolbar, native switches, and `GlassTrack` always remain native.

---

## 1. `AppButton`

Unified button component with Liquid Glass styling on macOS 26+ and native macOS 15 fallbacks. Supports both plain text titles and custom `@ViewBuilder` labels (e.g., icon buttons).

### Variants (`AppButtonVariant`)

| Variant | Default | macOS 26+ (Liquid Glass) | macOS 15 Fallback | Typical Use |
| :--- | :---: | :--- | :--- | :--- |
| `.glass` | Yes | `.buttonStyle(.glass)` + `.buttonBorderShape(.capsule)` | `.buttonStyle(.bordered)` + `.buttonBorderShape(.capsule)` | Cancel, Retry, Unblock, Browse…, Quit, Check Again |
| `.prominent` | — | `.buttonStyle(.glassProminent)` + `.buttonBorderShape(.capsule)` | `.buttonStyle(.borderedProminent)` + `.buttonBorderShape(.capsule)` | Save, Connect, Backup, Restore, Export |
| `.destructive` | — | Translucent red-tinted `.glassEffect` capsule + red text | Soft red capsule + red text | Remove, Reboot, Reset |
| `.ghost` | — | Transparent at rest; `.glassEffect` capsule on hover | Transparent at rest; subtle fill on hover | Low-emphasis inline actions |

### Props

| Prop | Type | Default | Notes |
| :--- | :--- | :--- | :--- |
| `variant` | `AppButtonVariant` | `.glass` | Visual style |
| `size` | `AppButtonSize` | `.regular` | `.regular` (form/dialog) or `.small` (table rows / inline) |
| `isBusy` | `Bool` | `false` | Swaps label for a `ProgressView` without changing button width |
| `isDisabled` | `Bool` | `false` | Disables interaction |
| `minWidth` | `CGFloat?` | `nil` | Optional minimum width (e.g. `74` in Administration) |

```swift
AppButton("Cancel") { dismiss() }
AppButton("Save", variant: .prominent, isBusy: isSaving, isDisabled: !canSave) { save() }
AppButton("Remove", variant: .destructive, size: .small, isBusy: isRemoving) { remove() }
AppButton("More", variant: .ghost, size: .small) { openMore() }
```

---

## 2. `AppInput`

Unified Liquid Glass capsule input supporting plain text, password reveal, copyable read-only values, fixed prefixes, and trailing suffixes.

### Surface Variants (`GlassSurfaceVariant`)

| Variant | Default | macOS 26+ (Liquid Glass) | macOS 15 Fallback |
| :--- | :---: | :--- | :--- |
| `.glass` | Yes | Always-visible `.glassEffect(.regular.interactive(), in: .capsule)` | Subtle capsule fill (`Color.primary.opacity(0.08)`) |
| `.ghost` | — | Transparent at rest; Liquid Glass capsule on hover or focus | Transparent at rest; subtle capsule fill on hover or focus |

### Functional Kinds (`AppInputKind`)

| Kind | Default | Behavior | Typical Use |
| :--- | :---: | :--- | :--- |
| `.text` | Yes | Editable text field; supports optional `prefix`, `suffix`, `digitsOnlyMaxLength`, and `onSubmit` | SSID, IP/DNS fields, Port, Device Model, Static IP octet |
| `.password` | — | `SecureField` / `TextField` toggle with an inset vertical separator and right-side eye icon (`eye` / `eye.slash`) | Wi-Fi Password, ISP Password, Router Admin Password |
| `.copyable` | — | Read-only selectable text with an inset vertical separator and right-side copy icon (`doc.on.doc` → green `checkmark`) | Remote Access URL |

### Props

| Prop | Type | Default | Notes |
| :--- | :--- | :--- | :--- |
| `kind` | `AppInputKind` | `.text` | Functional behavior |
| `variant` | `GlassSurfaceVariant` | `.glass` | `.glass` (always visible) or `.ghost` (hover/focus only) |
| `alignment` | `TextAlignment` | `.leading` | Text alignment inside the capsule |
| `prefix` | `String?` | `nil` | Fixed non-editable leading text (e.g. `"192.168.0."`) |
| `suffix` | `String?` | `nil` | Trailing unit text (e.g. `"KB/s"`) |
| `font` | `Font` | `.system(size: 13)` | Custom font (e.g. `.monospacedDigit()`) |
| `digitsOnlyMaxLength` | `Int?` | `nil` | Restricts input to numeric digits up to `N` characters |
| `onSubmit` | `(() -> Void)?` | `nil` | Triggered on Return key |

```swift
AppInput("SSID", text: $ssid)
AppInput("Password", text: $password, kind: .password)
AppInput(copyableText: "http://203.0.113.10:8080")
AppInput("100", text: $octet, prefix: "192.168.0.", digitsOnlyMaxLength: 3)
```

---

## 3. Select Components (`AppSelect`, `AppManualSelect`, `AppPrefixedManualSelect`)

All three select components share `GlassSurfaceVariant` (`.glass` default / `.ghost` hover-only) and open a floating native `NSMenu` so form row heights never shift.

### Surface Variants (`GlassSurfaceVariant`)

| Variant | Default | macOS 26+ (Liquid Glass) | macOS 15 Fallback |
| :--- | :---: | :--- | :--- |
| `.glass` | Yes | Always-visible `.glassEffect(.regular.interactive(), in: .capsule)` | Subtle capsule fill (`Color.primary.opacity(0.08)`) |
| `.ghost` | — | Transparent at rest; Liquid Glass capsule on hover (always visible while typing in manual mode) | Transparent at rest; subtle capsule fill on hover |

### Functional Variants

| Component | Behavior | Props Highlights | Typical Use |
| :--- | :--- | :--- | :--- |
| **`AppSelect<Option>`** | Predefined options list with optional SF Symbols and checkmark on active selection | `options: [SelectOption<Option>]`, `selection`, `variant`, `size` | Security Mode, Channel, Protocol, Connection Type, Refresh Intervals, Device Category |
| **`AppManualSelect`** | Predefined integer presets + **Manual…** option that switches inline into a numeric Liquid Glass input with optional `suffix` and apply checkmark | `presets`, `value`, `variant`, `size`, `suffix`, `minValue`, `maxValue`, `displayValueOnly`, `dimmedWhenUnset` | Port Forwarding Internal/External Ports, Speed Limits |
| **`AppPrefixedManualSelect`** | Predefined string options + **Manual…** option that switches inline into a fixed-prefix numeric input (e.g. `192.168.0.` + editable octet) with a trailing device picker menu | `prefix`, `options`, `suffixText`, `placeholder`, `maxDigits`, `variant` | Add Port Forwarding → Internal IP |
| **`BandwidthLimitSelect`** | Convenience wrapper over `AppManualSelect` formatted with `SpeedUnit` (`Mixed` / `KB/s` / `Mb/s`) | `activeLimitKBps`, `presetsKBps`, `unit`, `variant`, `size`, `dimWhenUnlimited` | Devices table, Saved Devices table, Edit Device sheet |

```swift
AppSelect("Security Mode", options: securityOptions, selection: $securityMode)
AppManualSelect(presets: portPresets, value: $port, minValue: 1, maxValue: 65535, displayValueOnly: true)
AppPrefixedManualSelect(prefix: "192.168.0.", options: deviceIPOptions, suffixText: $hostOctet)
BandwidthLimitSelect(activeLimitKBps: limit, presetsKBps: AppConfig.speedLimitPresetsKBps, unit: store.speedUnit, dimWhenUnlimited: false) { newLimit in ... }
```

---

## 4. Other Shared Controls

| Component | Purpose | macOS 26+ / 27+ | macOS 15 Fallback |
| :--- | :--- | :--- | :--- |
| **`GlassTrack`** | Segmented pill switcher (Speed Unit, Theme, Remote Access mode) | Native `.pickerStyle(.tabs)` + `.controlSize(.large)` + `.buttonBorderShape(.capsule)` (macOS 27+) | Native `.pickerStyle(.segmented)` |
| **`SettingsRow`** | Standard form row: title + optional detail description on the left, trailing control on the right | Same | Same |
| **`SortableColumnHeader`** | Single-click native SwiftUI `Menu` table column header (`Ascending Order` / `Descending Order`) | Same | Same |
| **`CopyableField`** | Selectable monospaced text with optional leading pin icon (Devices / Saved Devices IPs & MACs) | Same | Same |
| **`StaticIPOctetField`** | Convenience wrapper over `AppInput` with fixed 3-octet IP prefix and 3-digit numeric filter | Liquid Glass capsule | Subtle capsule fill |
