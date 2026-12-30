# Build, Signing & Packaging

## 1. Build Command

```bash
./scripts/bundle-app.sh debug    # or release
```

Outputs the signed macOS app bundle at `build/iNetwork.app`.

---

## 2. Target Platform & SDK Linking

- **Architecture:** Apple Silicon (`arm64`, M1 and newer) only. Intel (`x86_64`) Macs are intentionally unsupported (`LSArchitecturePriority = [arm64]`).
- **Deployment Target:** macOS 15.0+ minimum deployment target.
- **Critical Linker Flag:** `scripts/bundle-app.sh` passes:
  ```bash
  -Xlinker -platform_version -Xlinker macos -Xlinker 15.0 -Xlinker "${SDK_VER}"
  ```
  Plain `swift build` stamps `sdk 15.0` into `LC_BUILD_VERSION`, forcing macOS 26/27 into legacy macOS 15 compatibility mode (flat grey header bar, legacy switches, non-glass chrome). Explicitly linking the active SDK (`27.3`) unlocks full native Liquid Glass chrome on macOS 26/27 while keeping macOS 15 compatibility.

---

## 3. In-Place Bundling & Code Signing

- **In-Place Updates:** `bundle-app.sh` updates `build/iNetwork.app` in place (instead of `rm -rf build/iNetwork.app`) so the bundle keeps its inode and macOS Background Task Management (`backgroundtaskmanagementd`) identity across rebuilds — preventing **Open at Login** and **Allow in the Background** states from desynchronizing.
- **Apple Development Signing:** Ad-hoc signing (`codesign --sign -`) changes the binary CDHash on every rebuild, causing macOS Login Keychain to re-prompt for the keychain password on every build even after "Always Allow". `bundle-app.sh` automatically signs with the installed `Apple Development` identity (`com.inetwork.macos`) so Keychain trust persists across rebuilds.

---

## 4. Bundled Assets & Entitlements

- **Liquid Glass App Icon:** `resources/AppIcon.icon` is compiled via `xcrun actool` into `AppIcon.icns` and `Assets.car`.
- **LaunchAgent Plist:** `resources/com.inetwork.macos.monitor.plist` is copied into `Contents/Library/LaunchAgents/` for `SMAppService.agent`.
- **Local Networking (`resources/Info.plist`):** Sets `NSAppTransportSecurity.NSAllowsLocalNetworking = true` (allows plain HTTP to local LAN router IPs without weakening HTTPS) and `NSLocalNetworkUsageDescription`.
- **OUI Vendor Database:** `resources/oui-vendors.json` is bundled via SwiftPM resources (`iNetwork_iNetwork.bundle`).
