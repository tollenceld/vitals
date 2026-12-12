# Focused validation — 2026-10-26

Environment: Apple Silicon, macOS 27.0 (26A428), Xcode 27.0 (27A266a). Minimum deployment target remains macOS 15.0. Both distributions contain arm64 only.

| Check | Result |
| --- | --- |
| `Vitals`, Debug, macOS arm64 build | Passed. |
| `VitalsDirect`, Release, macOS arm64 build | Passed. |
| `VitalsTests/PublicIPTests` | Passed: numeric IPv4/IPv6, malformed/NUL/oversize rejection, manual-only fetch/refresh, recoverable timeout, deduplication and cancelled-result rejection. No live network in unit tests. |
| Sandboxed IP workflow | Passed on an ad-hoc-signed sandbox build with network-client and user-selected read/write entitlements. Network initially showed no lookup; one manual request returned an address and check time. Live addresses were not saved in project captures or reports. |
| CPU / GPU details | Checked in the running app: CPU's three primary groups present, both modules can remain expanded, no “更多信息” buttons or charts. Available temperature readings remain ordinary sensor rows. |
| Installed app | Updated `/Applications/Vitals.app` to Direct Release, verified bundle signature and running executable path. Prior installation backed up outside this repository. |
| Quota integration / rings | Preserved existing `CodexQuotaMonitor` and `MenuBarStatusItemIcon` implementations. Installed bundle is `com.vitals.direct`; startup enables quota monitoring. The temporary sandbox test app was stopped. No ring redesign or quota source removal. A bounded read through the same official `account/rateLimits/read` protocol returned usable current quota windows; no account values were written into this report. |
| Target isolation | Inspected App Store main executable **and** `Vitals.debug.dylib` / preview library. No references to the listed IOAVService, CoreDisplay private display entry point, DisplayServices brightness, libIOReport or AppleSMC paths; no private framework links. Direct retains these hardware paths. This bounded check is not an exhaustive API certification. |
| Third-party notice | Present in both app bundles. |
| Repository hygiene | `git diff --check` and shell syntax checks passed. Common private-key/token/credential-URL patterns found no matches in public working files or 160 reachable Git history blobs. Pattern scanning does not certify all secrets, personal content or rights. |

No full UI suite or screenshot matrix was run. macOS 15–25 material paths received compatibility/source review only; no old-system runtime was available. GitHub workflows were edited but not dispatched. Existing storage-source compiler warnings (unused local binding / future Swift 6 concurrency warning) and the harmless AppIntents metadata warning remain outside this focused change.

The source tree now retains current code, resources, tests, Xcode configuration, scripts, specs, license and public documentation. Superseded designs, desktop/QA captures, the old product-page prototype and prior local artifacts were moved to a local archive outside the repository; generated build caches were removed after installation. No commit, push or Git history rewrite was performed. Asset/contribution rights and historical personal content still require maintainer review before publishing an existing history.


## Settings redesign — 2026-10-29

- Direct Release and sandbox Debug builds passed with arm64 and macOS 15 deployment settings unchanged.
- Checked the installed Direct app's native sidebar, General/Modules/Displays/Tools/About categories, stable window title and size, readable module layout without scrolling, and explicit accessible switch names.
- Confirmed display-dependent controls are disabled while the master switch is off, enabled when it is on, and preserve their values after switching back off. The original display-enabled state was restored.
- Confirmed storage-analysis action and existing IP/Codex privacy explanations are present; merely opening settings did not run a storage scan or IP lookup. Existing About identity is retained with distribution/platform text.
- Removed the unused legacy status-source selector from the visible UI, retaining its stored keys and model calculations. Quota monitoring and menu-bar ring drawing code were unchanged.
- Updated `/Applications/Vitals.app` to the new ad-hoc-signed Direct Release and retained prior installations outside the repository. Returned to the normal menu-bar launch after focused inspection.
- No full unit/UI suite, screenshot matrix or older-system runtime was run for this view-only change. Existing unrelated storage compiler warnings remain.


## Storage integration — 2026-10-30

- Direct Release and App Store Debug builds passed, retaining macOS 15 and arm64. No full application test suite or screenshot matrix was run.
- All 20 `StorageAnalysisTests` passed. Relevant coverage includes aggregation/limits, explicit-only startup, cancellation, packages/symlinks, unreadable siblings, stable metadata signatures, nested changes with unchanged parent timestamps, reviewed-set validation, fixture-only Trash and refreshed results.
- The lazy-enumerator permission regression found during testing was fixed with an explicit readability check; an unreadable initial directory no longer looks empty and complete.
- Checked the installed Direct app: the launch/panel/menu routes use Settings, the initial storage page does not scan automatically, the native picker authorizes a synthetic folder, and the native table reports 442 KB across 8 inspected entries with expected file/folder sizes and percentages. Only synthetic files were used.
- Verified selecting a fixture file, adding it to the collector, opening the exact-item/path review sheet and cancelling without moving it. Real-user cleanup was not exercised. Service tests performed actual Trash operations only on disposable fixtures.
- Fixed an initial flexible-layout problem in the empty page and bounded the native Settings host proposal. Removed the large chart and redundant standalone-window implementation; native sidebar, table and controls keep the current appearance.
- Updated `/Applications/Vitals.app` with the ad-hoc-signed Direct Release; retained prior apps outside the repository. Quota sampling and ring-rendering source remained unchanged.
- No macOS 15 runtime or new sandbox UI authorization session was available/exercised in this follow-up; older-system compatibility and App Store scope/entitlements were reviewed in source and compiled. Public API use is not an App Review approval or a filesystem race guarantee.


## Multi-provider quota — 2026-10-31

- Final Direct Release and App Store Debug builds passed on Apple Silicon/macOS 27, preserving macOS 15 deployment and target sandbox settings. Installed Direct signature verifies. Only the existing AppIntents metadata-extraction notice appeared in final build logs; no new compilation errors.
- 45 distinct focused unit tests passed: the existing VitalsTests suite (Codex buckets/windows/credits and helper regressions included) plus 13 QuotaTests. The final quota-only rerun passed all 13 after the functional/UI follow-up; the final authentication-message recognition and finite-value presentation tweaks compiled in both final targets.
- Quota cases cover upstream window-role fixtures, server remaining/clamping, matching daily/weekly/monthly usage, missing period data, lifetime caps, absent/zero/negative caps, nonfinite percentages, BYOK requirements, reset/age/failure invalidation, authentication/offline/timeout/429 mapping, Retry-After date/seconds, preference migration, 0/1/2 ring footprints, cooldown/mutual exclusion, real cancellation of a disposable helper, cancellation/late-result suppression, and mock key connect/replace/remove plus rate-limit scheduling.
- OpenRouter tests use injected in-memory key storage and synthetic HTTP responses only. No real OpenRouter key was available/entered, no live OpenRouter quota request was used for validation, and native macOS Keychain storage has been compiled/reviewed rather than tested with a real key. The settings controls drive the same coordinator methods tested by those fixtures. No model requests, purchases, login/reset-credit operations, Claude probes or credential extraction were performed.
- Checked the installed Direct app's native settings: Quota Monitoring appears after Monitor Modules; Codex-only is the default, the real local Codex account returned a current weekly reading, explicit Codex/OpenRouter accessibility names are present, unconnected OpenRouter selection shows missing-key state, multiple and empty selections work, and the default Codex-only selection was restored. Secure-field/disabled connect/refresh and disabled Claude explanation are present. The ring renderer was exercised with synthetic values in both appearances; no full desktop screenshot matrix or real VoiceOver session was run.
- Removed a duplicate quota/time paragraph found in the settings inspection and replaced an unavailable sidebar symbol. No full UI automation suite or unrelated storage tests were rerun.
- Installed and verified the Direct build. Previous installations were backed up locally.
- Older macOS runtimes were unavailable. macOS 15 compatibility and the App Store exclusion boundaries were reviewed/compiled; current-system observations do not establish a macOS 15 runtime or App Review result. Existing system/panel/storage behavior was preserved.


## Codex update compatibility — 2026-11-06

- Checked official App Server documentation and local CLI `0.167.0-alpha.3.2`. The documented stdio initialize → initialized → account/rateLimits/read flow succeeds; no changed port was reproduced. Inspected only installed package metadata/launcher and quota responses, without reading authentication/config/session files or performing generation/login/reset-credit operations. No enforcement or future-policy guarantee is implied.
- Baseline installed app had Codex monitoring disabled. Re-enabling it returned a real current quota before code changes. The prior nested executable remains present; a failed CLI lookup was not reproduced during this investigation.
- Hardened discovery to prefer the current official bin/codex launcher, retain legacy binary layouts, support system/user Applications, and reject nonexecutable paths/directories or removed explicit paths with a missing-CLI error. Settings now explicitly distinguish disabled background monitoring from connection state. Existing disabled choices remain respected on launch; Codex was enabled here to restore the user's requested monitoring.
- All 15 QuotaTests passed, including new layout-discovery and missing/nonexecutable-path regressions, plus existing quota, cancellation, cooldown and mocked HTTP coverage. App Store Debug compiled as the focused test host; Direct Release final build passed. macOS 15/arm64 settings and sandbox feature boundaries remain unchanged. No full UI/sampler suite or screenshot matrix was run.
- Verified the installed Direct build shows Codex connected and displays the current weekly quota.


## Panel disclosure spring — 2026-11-06

- Replaced the zero-bounce 0.30-second smooth reveal with a native 0.48-second spring (bounce 0.28), allowing layout progress above 1 while clamping opacity. Subsequent rows and the existing host-height measurement follow that same progress; no second AppKit animation or content scaling was introduced. Collapse uses a 0.34-second zero-bounce spring to avoid reopening a thin strip at zero height. Chevron follows each direction; existing Reduce Motion handling remains intact.
- Direct Release incremental build and diff whitespace check passed. Preserved macOS 15/arm64 and existing material/host code. No unit/full UI suite, App Store build or screenshot matrix was run for this focused visual refinement.
- Focused native preview interaction check passed: CPU expanded with three detail groups, rapid collapse/reopen/reverse ended collapsed, and GPU expanded with expected details. Accessibility button-index actions were invalidated by live sampling; coordinate actions from the observed preview screenshot worked. This check establishes end states and interaction continuity, not a measured frame-time/overshoot trace. Real accessory-popover AX inspection timed out; the preview uses the same disclosure views and measured-height path, but does not establish a separate real-popover animation capture.
- Verified the installed Direct build and returned to the ordinary menu-bar launch after the preview check.

## Repository update — 2026-11-15

- The Direct Release build and sandboxed Debug test host built on Apple Silicon with Xcode 27.0.
- All 88 `VitalsTests` unit tests passed. They cover system metrics, preferences, storage analysis, public-IP detection and quota monitoring. OpenRouter tests use synthetic responses.
- The public README shows the reviewed dark and light panel captures.

## Panel grid & Liquid Glass refinement — 2026-12-09

- Refactored the monitor popover UI (`MonitorPanelView`, `CompactMetricBand`, `MonitorPalette`, `MetricDetailLayouts`, `PublicIPSection`, and Direct-only `DisplayControlsSection`) into a 3-2-1 concentric glass grid: 3 independent compute tiles (CPU, GPU, memory) with pure typographic hierarchy and 12-segment horizontal optical precision meters aligned with the menu bar C/G/M colors, symmetrical 2-column fan/storage pair (collapsing cleanly to a full-width storage card on App Store builds), full-width network and optional display-control cards, and 8 pt rounded-square specular footer action buttons.
- Replaced nested `.glassEffect()` hover overlays inside the native Liquid Glass `NSPopover` with low-alpha gradient fills and directional 0.75 pt specular borders, eliminating macOS 26+ double-refraction tint bleed while preserving Reduce Transparency and Increase Contrast fallbacks.
- Kept `MenuBarStatusItemIcon`, all samplers, quota/storage services, domain models, and accessibility identifiers (`panel.metric.*`, `panel.detail.*`, `storage.openAnalysis`, `network.detectPublicIP`) unchanged.
- Verified builds on Apple Silicon with Xcode 27.0 (macOS 15.0 minimum deployment target, arm64-only):
  - App Store `Vitals` (Debug) build passed (`** BUILD SUCCEEDED **`).
  - Direct `VitalsDirect` (Release) build packaged and verified running via `./scripts/build_and_run.sh --direct --configuration Release --verify`, followed by live on-device review.
- No full UI/unit test matrix or older macOS 15 runtime was rerun for this view-only panel refinement; `git diff --check` verified clean formatting.

## Panel disclosure and initial sizing — 2026-12-12

- Direct Release and App Store Debug built on Apple Silicon. All 33 tests in the focused `VitalsTests` suite passed, including viewport sizing and small-screen bounds.
- Checked the native Direct popover in dark and light appearances and updated the README captures. The fan and disk disclosures grew and shrank monotonically in the sampled window frames, preserving the width and upper anchor and returning to the compact height.
