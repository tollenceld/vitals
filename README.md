# Vitals

<p align="center">
  <img src="docs/images/icon.png" width="132" alt="Vitals icon">
</p>

<p align="center">
  <strong>System monitoring in your Mac’s menu bar.</strong>
</p>

Vitals is a native macOS app for Apple Silicon. Click the menu bar item to see CPU, GPU, memory, storage, network and power readings in a structured Liquid Glass panel. Tap any metric tile or card to expand details in place, or open Settings to analyze folders and manage the modules you use.

## Screenshots

| Dark appearance | Light appearance |
| --- | --- |
| ![Vitals monitoring CPU, GPU, memory, disk, network and battery in dark appearance](docs/images/panel-dark.png) | ![Vitals monitoring CPU, GPU, memory, disk, network and battery in light appearance](docs/images/panel-light.png) |

## Features

- **System monitor:** Independent Liquid Glass grid cards with 12-segment precision compute meters (CPU, GPU and memory), symmetrical fan/storage tiles, full-width network speeds, spring-driven in-place detail drawers and light or dark system appearance. The Direct build also shows fan and supported temperature readings.
- **Storage analysis:** Pick a folder, browse and sort by size, find large files, and review selected items before moving them to Trash.
- **Network:** See live transfer speeds and check the public IP used by Vitals on demand.
- **Direct build:** See CPU, GPU and memory at a glance in the menu bar, alongside optional Codex and OpenRouter quota rings. Control brightness, volume and contrast on supported displays.
- **Settings:** Choose visible modules and appearance, or enable launch at login. The sandboxed `Vitals` and `VitalsDirect` targets both support Apple Silicon and macOS 15 or later.

## Quota Monitoring (Direct)

Open **Settings → 额度监测**. Codex is selected by default and shows the remaining quota in its long-term window. Select OpenRouter to add an inner ring, or deselect both services to show just the system gauge. Gray dashes indicate that a current percentage is unavailable.

- **Codex:** install/sign in using the official app or CLI. Vitals prefers the official app’s `codex-cli/bin/codex` launcher, with legacy nested-binary and common CLI fallbacks in system/user Applications locations; you can also select your CLI executable. The app-server uses standard input/output, so no port number is required. It reads service-reported windows through the official local app-server every minute; no prompts, login files or session logs are read.
- **OpenRouter:** connect your own API Key. The read-only official `GET /api/v1/key` endpoint reports **key budget (USD), not account balance**. The key stays in Vitals' own macOS Keychain item. Server remaining is preferred; fallback uses only the matching reset-period counter. Uncapped keys show spending without an invented percentage. Selected monitoring runs every five minutes.

Manual refresh has a ten-second cooldown. Per-service requests never overlap; failures retain the previous timestamp and invalidate the live ring, rate limits back off, and disabling/removing a provider cancels its work. These integrations use each user's local account/key; there is no developer-hosted quota backend. App Store builds omit the quota settings and do not start these integrations.

Selected normalization/budget algorithms and fixtures are ported from MIT-licensed [CodexBar](https://github.com/steipete/CodexBar/tree/d8e55d39a83756e862b0db13a6b87bb8a898199e), pinned to that commit. No Node runtime, plugin host or upstream credential readers are included. See [provenance and license](Vitals/Resources/ThirdPartyNotices.txt) and [privacy](PRIVACY.md).

## Storage Analysis and Cleanup

Open **Settings → 存储分析**, or expand the Storage panel row and click **分析存储**. Choose a folder using the native picker; entering the page never starts a whole-disk scan. The standard table shows name, logical size and percentage, with folder navigation, search, multi-selection and a largest-file view. All entry points reuse the same Settings page and in-memory analysis session.

Add selected items to the compact collector, review the exact names, paths and sizes, then move them to Trash. Items can be removed from the collector before review. Protected roots, standard folders, symlinks and incomplete directories cannot be cleaned. Public Foundation file coordination and identity/containment checks are used before moving. Directory descendants are rechecked with a bounded metadata signature comparison, so a nested change cannot be hidden by an unchanged parent timestamp. No permanent-delete fallback or automatic emptying of Trash is provided.

Scanning runs in a serial background executor using lazy Foundation directory enumeration, remains cancellable, and checks a 2,000,000-entry / 100,000-directory / 180-second cooperative limit. Progress and partial previews are throttled; unreadable areas remain marked incomplete. Indexed ordinary files are capped at 75,000 and 256 per directory, plus the global largest 300; omitted entries are grouped without losing their sizes. Moving away from the page cancels the scan. OS filesystem calls may still wait for the OS to return.

Only metadata is read; file contents are not opened or intentionally downloaded. Logical file totals differ from physical space for APFS shared blocks, hard links, sparse files and cloud placeholders. The sandbox target uses user-selected read/write access and security-scoped URLs. No private scan API, shell command, privileged helper or full-disk access request is added. See [the interface review](docs/API_AUDIT.md).

## Requirements

- macOS 15 or later
- Apple Silicon Mac
- Xcode 26 or later with the macOS SDK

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
docs/                 API review, validation notes and curated screenshots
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

Build and launch locally (does not replace `/Applications/Vitals.app`):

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

The workflow produces an ad-hoc-signed Direct app, **not a Developer ID signed or notarized release**. Configure your own signing and notarization before offering a trusted public binary. Never commit signing material. The release helper commits, tags and pushes; it is not needed for local builds.

## API, Privacy and Open Source

The App Store target remains sandboxed; Direct-only fan monitoring, IOReport temperature access and display controls rely on undocumented macOS interfaces. GPU and extended battery readings also use undocumented driver property schemas through public IOKit calls. Hardware/OS availability and App Review acceptance are not guaranteed. See the [interface review](docs/API_AUDIT.md) for boundaries and primary references.

IP detection contacts [ipify](https://www.ipify.org/) only when requested. It reports the HTTPS egress used by Vitals, which may differ from other applications using a VPN or proxy. See [PRIVACY.md](PRIVACY.md). No results are logged or written to disk.

Project documentation covers contribution, security reporting, validation and third-party licenses. [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Validation](docs/VALIDATION.md) · [Third-party notices](Vitals/Resources/ThirdPartyNotices.txt) · [Change log](RELEASE_NOTES.md)

## License

[MIT](LICENSE); retained upstream notices are listed above.
