# Vitals

<p align="center">
  <img src="docs/images/icon.png" width="132" alt="Vitals icon">
</p>

<p align="center">
  <strong>macOS menu bar monitor for system vitals and Codex quota.</strong>
</p>

Vitals is a native SwiftUI menu bar app for Apple Silicon Macs. The Direct build
keeps the menu bar compact with one concentric CPU/GPU/memory gauge plus one long-term quota ring, then opens into a focused system panel
for CPU, GPU, fan, memory, storage, network, and power details.

## Highlights

- Direct-build menu bar concentric CPU/GPU/memory gauge and a long-term quota ring driven by Codex's current reported quota windows, with
  reset times, credits, separate reserve-model quota, update times, and server-classified limit states in the tooltip.
- Expandable system monitor panel with CPU, GPU, fan, memory, storage, network,
  and battery/power modules.
- Storage analysis window: user-selected folder scans, interactive sunburst maps, descending size lists, folder drill-down, largest files, a drag-and-drop collector, and reviewed cleanup to Trash. Available in both distribution targets.
- Native macOS implementation using Swift, SwiftUI, AppKit status items, and
  public system APIs where available.
- Theme-aware visual system with balanced and vivid palettes.
- macOS 15+ compatibility, with Liquid Glass enhancements guarded for newer
  macOS releases.
- Two distribution targets:
  - `Vitals`: sandboxed App Store-style target; external Codex quota access and
    display controls are excluded.
  - `VitalsDirect`: direct distribution target, display controls enabled behind
    `DIRECT_DISTRIBUTION` and `DISPLAY_CONTROL`.

## Screenshots

| Dark | Light |
| --- | --- |
| ![Vitals panel in dark mode](docs/images/panel-dark.jpg) | ![Vitals panel in light mode](docs/images/panel-light.jpg) |

![Expanded storage details](docs/images/panel-storage.jpg)

Codex quota is read from the installed Codex app-server every 60 seconds and on panel opening (with a short cooldown). Session logs are not used as a live quota source. The current service-reported window durations determine the gauges, including accounts with a single weekly window.

## Storage Analysis and Cleanup

Expand the Storage row and click **分析与清理存储**. The primary window pairs an interactive multilevel sunburst map with a descending-size list. Click a directory sector or list row to drill down; click the center or back button to return. Hover highlights the same item in the map and list. Direct builds select disks and common folders in-app; sandboxed builds use the native picker for access authorization.

Drag items into the collector at the bottom, or use a **+** button. Review the collector before moving its contents to Trash; individual items can be removed from the collector. Emptying Trash remains a separate action and moving to Trash does not immediately increase free space. Symbolic links are not traversed, protected top-level folders cannot be removed here, and changed items or incompletely scanned directories require a rescan. A large-file mode shows the largest 300 files/packages without repeating package contents.

Scans run in the background and can be cancelled. A scan stops at 2,000,000 metadata entries or 180 seconds and explicitly labels partial results. Metadata-only scanning does not open/download file contents; logical sizes can differ from physical storage because of cloud placeholders, sparse files, hard links, and APFS shared blocks. The App Store target uses user-selected read/write access and security-scoped URLs without privileged helpers or full-disk access.

## Requirements

- macOS 15 or later
- Apple Silicon Mac
- Xcode with the macOS SDK

Intel Macs are not supported.

## Project Structure

```text
Vitals/App/           App entry point, status item controller, commands, logging
Vitals/Models/        Shared domain models, thresholds, load-state helpers
Vitals/Samplers/      Independent system metric samplers
Vitals/Services/      Non-UI services such as Codex quota monitoring
Vitals/Settings/      User settings persistence
Vitals/Views/         SwiftUI panel, menu bar, and settings views
VitalsDirectOnly/     Direct-distribution display control code
VitalsTests/          Swift Testing unit tests
VitalsUITests/        XCTest UI tests
docs/                 Screenshots and static product page assets
openspec/             Current product/spec requirements
scripts/              Local build, run, and release helpers
```

## Build and Run

List schemes:

```bash
xcodebuild -list -project vitals.xcodeproj
```

Build the sandboxed target:

```bash
xcodebuild -project vitals.xcodeproj -scheme Vitals -configuration Debug -destination 'platform=macOS' build
```

Build and launch locally:

```bash
./scripts/build_and_run.sh
```

Build and launch the Direct target:

```bash
./scripts/build_and_run.sh --direct
```

Verify the app launches:

```bash
./scripts/build_and_run.sh --verify
```

Run unit tests:

```bash
xcodebuild test -project vitals.xcodeproj -scheme Vitals -destination 'platform=macOS' -only-testing:VitalsTests
```

## Packaging

The release workflow builds the Direct target and packages `Vitals.app` into a
DMG. To publish a version from a clean `main` branch:

```bash
./scripts/release.sh 0.7.0 "Release notes"
```

Unsigned local builds may need quarantine removal after manual installation:

```bash
sudo xattr -cr /Applications/Vitals.app
```

## License

MIT
