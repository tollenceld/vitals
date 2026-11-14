# Repository Guidelines

## Project Structure & Module Organization

`Vitals/` contains the macOS SwiftUI menu bar app. Source is grouped by responsibility:

- `Vitals/App/`: app entry point, AppKit status item controller, settings-window presenter, app commands, and logging.
- `Vitals/Models/`: shared domain models, thresholds, sampling errors, thermal/load state helpers.
- `Vitals/Samplers/`: independent system metric samplers.
- `Vitals/Services/`: non-UI services such as Codex quota monitoring.
- `Vitals/Settings/`: user settings persistence.
- `Vitals/Views/`: SwiftUI panel, menu bar, and settings views.

Image and color assets live in `Vitals/Assets.xcassets/`. The physical app icon resource is `Vitals/VitalsPhysicalIcon.icns`.

`Vitals/Samplers/` contains independent sampler implementations: `CPUSampler.swift`, `GPUSampler.swift`, `FanSampler.swift`, `MemorySampler.swift`, `StorageSampler.swift`, `NetworkSampler.swift`, `BatterySampler.swift`, `ThermalSensorSampler.swift`, plus shared utilities `IOKitUtils.swift`, `Utils.swift`, the `MonitorSampler.swift` protocol, and `SystemMonitorSampler.swift` as the sampler coordinator.

`Vitals/Views/Panel/` contains the monitor popover UI and reusable panel components: `MonitorPanelView.swift`, `MetricDetailLayouts.swift`, `MonitorPalette.swift`, `PublicIPSection.swift`, and `PanelMotion.swift`.

`VitalsTests/` uses Swift Testing for unit tests covering sampler/model logic and settings persistence. `VitalsUITests/` contains XCTest UI and launch tests.

`VitalsDirectOnly/` contains display control code (`DisplayDDCBridge.swift`, `DisplayControlsSection.swift`) compiled only in the Direct distribution build behind `DISPLAY_CONTROL` flags.

`openspec/` stores current product/spec requirements; update it when behavior or UI requirements change. `docs/` holds public documentation and curated screenshots.

## Platform Support

The product supports macOS 15 and later. Preserve compatibility with macOS 15 through the latest macOS release when changing app code, UI, build settings, tests, and documentation.

Do not support Intel Macs. Treat the app as Apple Silicon only for build settings, implementation choices, testing, and feasibility discussions.

## Distribution Model

The project supports two build targets:

- **App Store target**: `ENABLE_APP_SANDBOX = YES`, excludes `VitalsDirectOnly/` files, no display controls.
- **Direct target**: `ENABLE_APP_SANDBOX = NO` (or disabled), includes `VitalsDirectOnly/`, compiles display-control code behind `DIRECT_DISTRIBUTION` and `DISPLAY_CONTROL` build flags.

Both targets are arm64-only. Do not add x86_64 support.

## Build, Test, and Development Commands

- `./scripts/build_and_run.sh`: build and launch the sandboxed target locally.
- `./scripts/build_and_run.sh --direct`: build and launch the Direct target locally.
- `./scripts/build_and_run.sh --verify`: build, launch, and verify that the app process starts.
- `xcodebuild -list -project vitals.xcodeproj`: list targets and schemes.
- `xcodebuild -project vitals.xcodeproj -scheme Vitals -configuration Debug build`: build the app from the command line.
- `xcodebuild test -project vitals.xcodeproj -scheme Vitals -destination 'platform=macOS'`: run unit and UI tests where macOS UI test services are available.
Use Xcode for interactive debugging when needed. For routine local launches, prefer `./scripts/build_and_run.sh` so the same kill/build/run path is used across contributors.

## Sandbox Requirements

App Sandbox is a product requirement for the App Store `Vitals` target; keep `ENABLE_APP_SANDBOX = YES` for that target. The Direct target may disable sandboxing to support display controls.

Before adding a metric that needs privileged, cross-process, kernel, command-line, or private-system access, verify that it works from a sandboxed macOS app using public Apple APIs and documented entitlements. If a metric only works by running unsandboxed helpers, privileged tools, private entitlements, or shell utilities such as `nettop`, do not implement it in the App Store target UI. Prefer omitting the feature over showing placeholder states that never resolve.

Display controls (brightness, volume, contrast) are restricted to the Direct build only. They must not appear in the App Store build.

## Coding Style & Naming Conventions

Follow Swift API Design Guidelines: types in `UpperCamelCase`, properties/functions in `lowerCamelCase`, and clear domain names such as `MonitorStore` or `SystemMonitorSampler`. Use 4-space indentation in Swift. Keep SwiftUI views small and state ownership explicit through `@StateObject`, `@ObservedObject`, and model types. Prefer existing files and patterns before adding new abstractions.

## Testing Guidelines

Add unit coverage in `VitalsTests` for sampler/model logic and UI-level coverage in `VitalsUITests` for launch and visible workflows. Name Swift Testing methods after the expected behavior, for example `@Test func samplerReportsMemoryUsage()`. Keep UI tests resilient by asserting stable labels, window titles, and core states rather than animation timing.

For focused UI appearance or animation refinements, default to an incremental build of the affected distribution and one focused interaction check. Do not run full test suites or full screenshot matrices by default. Broaden validation only for relevant sampler/model/persistence/distribution changes, a concrete regression, or an explicit user request.

## Commit & Pull Request Guidelines

Recent history uses short commits, sometimes with bracketed Chinese prefixes such as `[删除] 重构项目文档路径结构`. Keep messages imperative and scoped, for example `[修复] 修正内存采样显示` or `Add sampler tests`.

Pull requests should include a concise summary, test results, linked issue/spec change when relevant, and screenshots or screen recordings for menu bar, popover, or visual asset changes. Do not commit `xcuserdata/`, build products, or generated local caches.
