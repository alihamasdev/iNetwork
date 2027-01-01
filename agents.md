# iNetwork — Project Instructions

## Workflow & Build Rules
- **Dual-platform parity**: **macOS (`apps/macos/`)** and **Windows 11 (`apps/windows/`)** are at full feature and native UI parity. Whenever implementing a feature, fixing a shared bug, or listing implementation details, design and implement for **both macOS and Windows** (unless the user explicitly scopes a change to one platform).
- **Dev builds only locally (never run production builds locally)**:
  - Production releases (`.dmg` and `.exe` installers) are built exclusively via GitHub Actions in `.github/workflows/build.yml` (`v*` git tags publish releases; manual **Run workflow** runs build-only verification).
  - **macOS (`apps/macos/`)**: Build the isolated dev app with `./apps/macos/scripts/bundle-app.sh debug` (outputs `apps/macos/build/iNetwork Dev.app` with red `DevIcon.icon` and bundle ID `com.inetwork.macos.dev`) and open it after changes.
  - **Windows 11 (`apps/windows/`)**: Written in `C#` / `.NET 8` / `WinUI 3` on macOS, then synced and built as `Debug` inside the Windows 11 ARM64 VM (`VM@192.168.0.112` via `~/.ssh/id_ed25519_win_dev` in `C:\iNetwork-dev` using `dotnet build -p:Platform=ARM64 -r win-arm64 --no-self-contained`). Outputs **`iNetwork Dev`** with red `dev-icon.ico` and isolated mutex/startup/task names. **Always launch `iNetwork Dev` on the VM desktop after building** so the user can visually verify changes immediately.
- **Keep documentation in sync**: Whenever API routes, compatible routers, polling/background behavior, or build/packaging settings change, update the corresponding file in `docs/`.
- **Target Platforms**:
  - **macOS**: Apple Silicon (`arm64`, M1+) only, macOS 15+ deployment target, Swift 6.2+ with Approachable Concurrency (`defaultIsolation(MainActor.self)` + `NonisolatedNonsendingByDefault`). Intel (`x86_64`) Macs are unsupported.
  - **Windows 11**: Windows 11 (`win-x64` for release installers, `win-arm64` supported for VM dev builds), C# 12 / `.NET 8` / WinUI 3 (Windows App SDK).
- **File Naming**: Use lowercase `kebab-case` for all files and directories (including docs).
- **Terminology**: **"Tenda Web"** refers to the router's built-in browser admin panel (`http://192.168.0.1` / `tendawifi.com`), distinct from **iNetwork** (our native macOS and Windows 11 app). Never use third-party reference brand names in structs, files, or docs.

## Native-First UI Policy (macOS & Windows)
- Prefer native OS components over custom wrappers (C# / WinUI 3 native controls on Windows; native SwiftUI/AppKit controls on macOS).
- **Custom Wrapper Approval Rule**: If a native component does not support a requested change, tell the user first that changing it requires a custom wrapper and get explicit approval before creating one.

## Documentation Index (`docs/`)
- `docs/api-routes.md` — Platform-independent Tenda F3 HTTP API routes and live `GoAhead-Webs` firmware quirks.
- `docs/compatible-routers.md` — Platform-independent list of compatible/unsupported Tenda router models and behavior on non-Tenda routers and mobile hotspots.
- `docs/build-and-packaging.md` — Local dev build commands for macOS (`iNetwork Dev`) and Windows 11 (`iNetwork Dev`), CI release pipeline overview, signing notes, and shared assets.
- `docs/polling-and-background.md` — Split `getStatus`/`getQos` polling rates, background monitoring behavior, and launch-at-login sync for both macOS and Windows 11.
