# iNetwork — Project Instructions

## Workflow & Build Rules
- **Always build & launch after code changes**: After making Swift/resource changes, rebuild (`./scripts/bundle-app.sh debug`), quit any running `iNetwork` instance (`pkill -x iNetwork`), and open `build/iNetwork.app` so the latest build is immediately running on the desktop.
- **Keep documentation in sync**: Whenever UI components, API routes, architecture, polling/background behavior, or build/packaging settings change, update the corresponding file in `docs/`.
- **Target Platform**: Apple Silicon (`arm64`, M1+) only, macOS 15+ deployment target, Swift 6.2 with Approachable Concurrency (`defaultIsolation(MainActor.self)` + `NonisolatedNonsendingByDefault`). Intel (`x86_64`) Macs are unsupported.
- **File Naming**: Use lowercase `kebab-case` for all files and directories (including docs).
- **Terminology**: **"Tenda Web"** refers to the router's built-in browser admin panel (`http://192.168.0.1` / `tendawifi.com`), distinct from **iNetwork** (this native macOS app). Never use third-party reference brand names in structs, files, or docs.

## Native-First UI Policy (macOS & Future Windows)
- Prefer native OS components over custom wrappers — except `Table` on macOS (grouped card tables with `UI.SortableColumnHeader` are used intentionally) and the unified Liquid Glass controls documented in `docs/ui.md`.
- For any future **Windows** version (e.g., C# / WinUI 3), native Windows components are always the first priority.
- **Custom Wrapper Approval Rule**: If a native component does not support a requested change, tell the user first that changing it requires a custom wrapper and get explicit approval before creating one.

## Documentation Index (`docs/`)
- `docs/architecture.md` — Product overview, file-by-file codebase breakdown (app, models, services, views), and deferred roadmap.
- `docs/ui.md` — Custom reusable UI components under `enum UI` (`UI.Button`, `UI.Input`, `UI.Select`, `UI.ManualSelect`, `UI.PrefixedManualSelect`, `UI.BandwidthLimitSelect`, `UI.GlassTrack`, etc.) and all their variants/props.
- `docs/api-routes.md` — Active Tenda F3 HTTP API routes (with where each is used) and live `GoAhead-Webs` firmware quirks.
- `docs/compatible-routers.md` — Compatible/unsupported Tenda router models and behavior on non-Tenda routers and mobile hotspots.
- `docs/build-and-packaging.md` — `bundle-app.sh`, macOS 27 SDK linking flags, in-place bundling, Apple Development signing, icon compilation, and `Info.plist` ATS setup.
- `docs/polling-and-background.md` — Split `getStatus`/`getQos` polling rates, post-`⌘Q` headless `SMAppService.agent` monitoring, `Open at Login` (`SMAppService.mainApp`), and System Settings approval sync.
