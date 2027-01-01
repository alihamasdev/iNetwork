# Build, Signing & Dev Workflow

Local builds are **dev-only** (`iNetwork Dev` with red dev icons and isolated runtime identities so they never collide with installed production/alpha builds). Production installers (`iNetwork-arm64.dmg` and `iNetwork-x64.exe`) are built exclusively in GitHub Actions via `.github/workflows/build.yml`.

---

## 1. Local Dev Build Commands

### macOS (`apps/macos/`)
```bash
# Dev app bundle (outputs apps/macos/build/iNetwork Dev.app with red DevIcon.icon)
./apps/macos/scripts/bundle-app.sh debug
```
- **Dev identity:** App name `iNetwork Dev`, bundle ID `com.inetwork.macos.dev`, red Liquid Glass icon (`apps/macos/resources/DevIcon.icon`).
- **In-Place Updates:** `bundle-app.sh` updates `apps/macos/build/iNetwork Dev.app` in place so macOS preserves bundle identity across rebuilds.

### Windows 11 (`apps/windows/`)
```powershell
# Dev build inside Windows 11 ARM64 VM (VM@192.168.0.112, C:\iNetwork-dev)
dotnet build C:\iNetwork-dev\apps\windows -p:Platform=ARM64 -r win-arm64 --no-self-contained
```
- **Stack:** C# / `.NET 8` / WinUI 3 (Windows App SDK), targeting Windows 11 (`win-arm64` in VM dev builds, `win-x64` in CI release installers).
- **Dev identity (`#if DEBUG`):** Window title `iNetwork Dev`, red icon (`apps/windows/assets/dev-icon.ico`), isolated single-instance mutex (`Local\iNetworkDev.GuiInstance`), Startup key (`iNetwork Dev`), and Task Scheduler task (`iNetwork Dev Background Monitor`). None of these dev assets or identities are included in Release builds.
- **Workflow:** Sources in `apps/windows/` and `shared/oui-vendors.json` are edited on macOS, synced over OpenSSH (`~/.ssh/id_ed25519_win_dev`) to `VM@192.168.0.112`, built, and launched directly on the VM desktop.

---

## 2. Production Releases (GitHub Actions Only)

All production and pre-release packages are built solely by `.github/workflows/build.yml`:
- **Manual `Run workflow`:** Build-only verification across both macOS (`macos-26`, arm64) and Windows (`windows-latest`, x64). Uploads Artifacts; never creates a GitHub Release.
- **Git tag push (`v*`, e.g. `v1.0.0-alpha.1`, `v1.0.0-beta.1`, `v1.0.0`):**
  1. Validates SemVer format and blocks duplicate releases.
  2. Builds signed **`iNetwork-arm64.dmg`** (macOS) and **`iNetwork-x64.exe`** (Windows smart installer, ~21 MB, auto-downloads `.NET 8 Desktop Runtime` only if missing and registers the on-demand Manual `iNetworkUsageHelper` service for UAC-free **Current Usage**).
  3. Publishes the GitHub Release (auto-marked **Pre-release** for `-alpha` / `-beta` / `-rc`, or **Latest** for stable).

---

## 3. macOS SDK, Signing & Assets

- **Target Platform:** Apple Silicon (`arm64`, M1 and newer) only, macOS 15.0+ minimum deployment target. Intel (`x86_64`) Macs are intentionally unsupported (`LSArchitecturePriority = [arm64]`).
- **SDK Linking Flag:** `apps/macos/scripts/bundle-app.sh` passes:
  ```bash
  -Xlinker -platform_version -Xlinker macos -Xlinker 15.0 -Xlinker "${SDK_VER}"
  ```
  Plain `swift build` stamps `sdk 15.0` into `LC_BUILD_VERSION`, forcing macOS 26/27 into legacy macOS 15 compatibility mode. Explicitly linking the active SDK unlocks native Liquid Glass chrome on macOS 26/27 while keeping macOS 15 compatibility.
- **Apple Development Signing:** Ad-hoc signing (`codesign --sign -`) changes the binary CDHash on every rebuild and causes macOS Login Keychain to re-prompt. `bundle-app.sh` signs with the installed `Apple Development` identity (and CI imports the `.p12` from GitHub Secrets) so Keychain trust persists across rebuilds.
- **Bundled macOS Assets:**
  - **Icons:** `apps/macos/resources/AppIcon.icon` (`icon.svg` + `icon-dark.svg`, release) and `apps/macos/resources/DevIcon.icon` (`icon.svg`, debug only) are compiled via `xcrun actool`.
  - **LaunchAgent Plist:** `apps/macos/resources/com.inetwork.macos.monitor.plist` is copied into `Contents/Library/LaunchAgents/` for `SMAppService.agent`.
  - **Local Networking (`apps/macos/resources/Info.plist`):** Sets `NSAppTransportSecurity.NSAllowsLocalNetworking = true` and `NSLocalNetworkUsageDescription`.

---

## 4. Shared Assets

- **OUI Vendor Database (`shared/oui-vendors.json`):** Single source of truth shared across platforms — copied into `Contents/Resources/oui-vendors.json` by `apps/macos/scripts/bundle-app.sh` on macOS, and bundled alongside the Windows app in `apps/windows/`.
