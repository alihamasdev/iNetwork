# Build, Signing & Packaging

Only build the platform currently being modified. When modifying `apps/macos/`, confirm with the user before building (preferring the release DMG for installation into `/Applications` so extra dev `.app` bundles don't create duplicate entries in macOS Login Items).

---

## 1. Build Commands

### macOS (`apps/macos/`)
```bash
# Dev app bundle (outputs apps/macos/build/iNetwork.app)
./apps/macos/scripts/bundle-app.sh debug

# Production release DMG (outputs apps/macos/build/iNetwork-<version>-arm64.dmg and removes intermediate .app)
./apps/macos/scripts/create-dmg.sh
```

### Windows 11 (`apps/windows/`)
```powershell
# Debug build (x64, run on Windows 11 locally, over LAN OpenSSH, or in CI)
dotnet build apps/windows -p:Platform=x64

# Release build (x64)
dotnet build apps/windows -c Release -p:Platform=x64
```
- **Stack:** C# / `.NET 8` / WinUI 3 (Windows App SDK), targeting Windows 11 (`win-x64` / `win-arm64`).
- **Workflow:** Sources in `apps/windows/` and `shared/oui-vendors.json` are edited on macOS and compiled/tested on Windows 11.

---

## 2. macOS Packaging, SDK & Signing

- **Target Platform:** Apple Silicon (`arm64`, M1 and newer) only, macOS 15.0+ minimum deployment target. Intel (`x86_64`) Macs are intentionally unsupported (`LSArchitecturePriority = [arm64]`).
- **SDK Linking Flag:** `apps/macos/scripts/bundle-app.sh` passes:
  ```bash
  -Xlinker -platform_version -Xlinker macos -Xlinker 15.0 -Xlinker "${SDK_VER}"
  ```
  Plain `swift build` stamps `sdk 15.0` into `LC_BUILD_VERSION`, forcing macOS 26/27 into legacy macOS 15 compatibility mode. Explicitly linking the active SDK unlocks native Liquid Glass chrome on macOS 26/27 while keeping macOS 15 compatibility.
- **In-Place Updates:** `bundle-app.sh` updates `apps/macos/build/iNetwork.app` in place (instead of deleting it first) so the bundle preserves its inode and macOS Background Task Management identity across rebuilds.
- **Apple Development Signing:** Ad-hoc signing (`codesign --sign -`) changes the binary CDHash on every rebuild and causes macOS Login Keychain to re-prompt. `bundle-app.sh` signs with the installed `Apple Development` identity (`com.inetwork.macos`) so Keychain trust persists across rebuilds.
- **Bundled macOS Assets:**
  - **App Icon:** `apps/macos/resources/AppIcon.icon` is compiled via `xcrun actool` into `AppIcon.icns` and `Assets.car`.
  - **LaunchAgent Plist:** `apps/macos/resources/com.inetwork.macos.monitor.plist` is copied into `Contents/Library/LaunchAgents/` for `SMAppService.agent`.
  - **Local Networking (`apps/macos/resources/Info.plist`):** Sets `NSAppTransportSecurity.NSAllowsLocalNetworking = true` and `NSLocalNetworkUsageDescription`.

---

## 3. Shared Assets

- **OUI Vendor Database (`shared/oui-vendors.json`):** Single source of truth shared across platforms — copied into `Contents/Resources/oui-vendors.json` by `apps/macos/scripts/bundle-app.sh` on macOS, and bundled alongside the Windows app in `apps/windows/`.
