# iNetwork — Project Instructions

## Workflow & Build Rules
- **Active focus**: We are currently focused on building the **Windows 11** app (`apps/windows/`). The macOS app (`apps/macos/`) is feature-complete and should only be modified if a specific fix or feature is requested.
- **Platform-scoped builds only**: Never build an app that was not modified.
  - **Windows (`apps/windows/`)**: Written in `C#` / `.NET 8` / `WinUI 3` on macOS, then compiled and tested on Windows 11 (over LAN OpenSSH or CI) using `dotnet build`.
  - **macOS (`apps/macos/`)**: Do **not** auto-build the macOS app. If Swift/resource changes are made under `apps/macos/`, **ask the user first** whether they want to rebuild (`./apps/macos/scripts/bundle-app.sh debug` or `./apps/macos/scripts/create-dmg.sh`) so extra dev `.app` bundles don't create duplicate entries in macOS Login Items.
- **Keep documentation in sync**: Whenever API routes, compatible routers, polling/background behavior, or build/packaging settings change, update the corresponding file in `docs/`.
- **Target Platform**: Apple Silicon (`arm64`, M1+) only, macOS 15+ deployment target, Swift 6.2 with Approachable Concurrency (`defaultIsolation(MainActor.self)` + `NonisolatedNonsendingByDefault`). Intel (`x86_64`) Macs are unsupported.
- **File Naming**: Use lowercase `kebab-case` for all files and directories (including docs).
- **Terminology**: **"Tenda Web"** refers to the router's built-in browser admin panel (`http://192.168.0.1` / `tendawifi.com`), distinct from **iNetwork** (this native macOS app). Never use third-party reference brand names in structs, files, or docs.

## Native-First UI Policy (macOS & Windows)
- Prefer native OS components over custom wrappers (C# / WinUI 3 native controls on Windows; native SwiftUI/AppKit controls on macOS).
- **Custom Wrapper Approval Rule**: If a native component does not support a requested change, tell the user first that changing it requires a custom wrapper and get explicit approval before creating one.

## Documentation Index (`docs/`)
- `docs/api-routes.md` — Platform-independent Tenda F3 HTTP API routes and live `GoAhead-Webs` firmware quirks.
- `docs/compatible-routers.md` — Platform-independent list of compatible/unsupported Tenda router models and behavior on non-Tenda routers and mobile hotspots.
- `docs/build-and-packaging.md` — Build commands for both macOS (`apps/macos/`) and Windows 11 (`apps/windows/`), macOS packaging/signing notes, and shared assets.
- `docs/polling-and-background.md` — Split `getStatus`/`getQos` polling rates, background monitoring behavior, and launch-at-login sync (macOS reference; Windows details will be added as implemented).
