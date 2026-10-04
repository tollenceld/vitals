# Vitals OpenSpec

## Purpose
Vitals is a macOS menu bar monitor for system vitals and, in the Direct build, Codex quota. The Direct status item stays compact with one low-frequency concentric CPU/GPU/memory gauge plus one app-server-driven long-term quota ring; the sandboxed App Store target uses a neutral status icon. The popover exposes actionable system detail for CPU, GPU, fan, memory, storage, network, battery, and Direct-only display controls.

The product should keep a compliant App Store build while allowing a Direct distribution build with optional non-sandbox display control for brightness, volume, and contrast. The App Store build must remain sandboxed and must exclude non-App-Store-safe display control code and UI.

Display controls should be practical rather than exhaustive: each detected display gets its own compact section with sliders for enabled controls. Sliders show percentage while being adjusted. Settings stay intentionally minimal with four global switches: show built-in displays, enable brightness control, enable volume control, and enable contrast control.

## Product Direction
- Keep the menu bar legible and compact: one concentric CPU/GPU/memory gauge with an embedded `C`/`G`/`M` legend plus one long-term quota ring in Direct builds, or one neutral status icon in sandboxed builds.
- Keep the popover compact: unified hardware metrics with expandable detail rows. Storage analysis and reviewed cleanup open a separate resizable window with folder-size and large-file lists.
- Prioritize readability over raw density.
- Treat CPU, GPU, fan, memory, storage, network, and battery as the core metric set.
- Treat display controls as an optional Direct-build capability, not as part of the App Store feature set.
- Group display controls by display so multiple external monitors remain understandable.
- Show built-in display controls by default in Direct builds, with a setting to hide built-in displays and show only external displays.
- Keep display-control settings to four simple toggles; avoid advanced per-monitor tuning in the initial implementation.
- Support system appearance automatically, including light and dark mode.

## Technical Context
- Platform: macOS 15+ SwiftUI menu bar app for Apple Silicon Macs only.
- Visual system: SwiftUI Liquid Glass on macOS 26 and later, with material-backed fallback surfaces on macOS 15 through macOS 25.
- Data sources: Mach host stats, filesystem stats, network interfaces, IOKit power sources, IOKit registry/IOAccelerator for GPU; best-effort dynamic IOReport temperatures and AppleSMC fan readings are Direct-only.
- Current UI structure: AppKit `NSStatusItem` + `NSPopover` shell, SwiftUI `MonitorPanelView`, `MenuBarStatusItemIcon`, `CodexQuotaMonitor`, and `SystemMonitorSampler`. Codex quotas use current `account/rateLimits/read` responses, with independent model buckets kept separate from the main Codex gauge.
- Distribution model: one main branch with separate App Store and Direct targets/schemes. Both app targets are arm64-only. The App Store target keeps `ENABLE_APP_SANDBOX = YES` and excludes display-control implementation files. The Direct target disables App Sandbox, uses Developer ID signing and notarization, and compiles display-control code behind build flags such as `DIRECT_DISTRIBUTION` and `DISPLAY_CONTROL`.
- Display-control references may be kept locally under ignored `docs/MonitorControl-main/` when needed. Do not require that reference checkout to build or test the app.
- Display-control feasibility: brightness, volume, and contrast are feasible for the Direct build but hardware support varies by monitor, cable, transport, and macOS/Apple Silicon behavior. Unsupported controls should be omitted or disabled per display rather than represented as working sliders.
- App Store constraint: non-sandbox/private display-control paths must not ship in the App Store target. The App Store build should omit display-control UI instead of showing controls that cannot function.
