## ADDED Requirements

### Requirement: Compact System And Quota Status-Bar Item
The Direct-distribution menu bar item SHALL render one compact concentric CPU/GPU/memory gauge followed by one equally sized optional quota region. Codex-only SHALL be the default selection. Multiple selected services SHALL share concentric thin rings (Codex outer, OpenRouter inner), with no extra width or overlaid percentage labels. No selection SHALL hide that region while preserving the system gauge.

#### Scenario: App Store build runs in the sandbox
- **WHEN** the sandboxed App Store target launches
- **THEN** it shows the neutral Vitals status icon
- **AND** it does not launch an external Codex executable
- **AND** it does not display quota placeholders for data the sandbox cannot access.

#### Scenario: Quota data is available
- **WHEN** Codex quota data is available
- **THEN** the ring derives remaining percentages from the service-reported `usedPercent`
- **AND** if the main Codex bucket reports a 300-minute window, the ring splits into an upper five-hour arc and a lower weekly arc or longest additional window, with a center diamond when only Codex is selected
- **AND** without a 300-minute window the previous single arc remains, showing the weekly window when present or the longest eligible window
- **AND** the tooltip identifies each window using its service-reported duration and reset time
- **AND** CPU, GPU, and memory usage appear as the outer, middle, and inner arcs of the left system gauge
- **AND** color-matched `C`, `G`, and `M` labels sit inside the system gauge's open side
- **AND** the system gauge uses the same open-ring visual language and footprint as the quota gauge without showing persistent percentages
- **AND** exact percentages remain available in the status-item tooltip.

#### Scenario: Only one quota window is available
- **WHEN** the current Codex bucket reports only a weekly-or-longer window
- **THEN** the long-term ring shows that remaining percentage
- **WHEN** the bucket reports only a 300-minute window
- **THEN** the upper arc shows its remaining percentage and the lower arc uses the unknown style
- **WHEN** the bucket reports only another shorter window
- **THEN** the long-term ring remains visibly unknown.

#### Scenario: Multiple metered buckets are returned
- **WHEN** `rateLimitsByLimitId` contains more than one metered bucket
- **THEN** Vitals prefers the exact `codex` bucket
- **AND** otherwise uses the backward-compatible `rateLimits` bucket
- **AND** never combines windows from unrelated buckets into the displayed long-term ring.

#### Scenario: Account continuation or blocking state is returned
- **WHEN** Codex returns credits, an individual spend-control limit, or `rateLimitReachedType`
- **THEN** the tooltip reports the server-provided continuation and blocking state
- **AND** the ring percentages continue to represent the reported quota windows without inventing a percentage.

#### Scenario: Quota data is unavailable
- **WHEN** quota data has not loaded or cannot be fetched
- **THEN** the default ring remains visible with a no-data placeholder until a window is known
- **AND** for a known five-hour layout, each stale, failed or reset window uses the unknown style independently of the other window's live value.

#### Scenario: Light and dark appearance
- **WHEN** the system appearance changes
- **THEN** the meters and ring remain readable against the macOS menu bar.

### Requirement: Efficient Menu-Bar Metric Sampling
The persistent CPU, GPU, and memory gauges SHALL use one low-frequency sampling schedule, public Mach counters and IOKit registry queries. IOAccelerator property schemas are undocumented and SHALL be treated as optional, with no App Store approval guarantee.

#### Scenario: Monitor panel is closed
- **WHEN** only the menu bar item is visible
- **THEN** CPU, GPU, and memory refresh no more often than every five seconds
- **AND** the sampling pass reads only Mach CPU/memory counters and the cached IOAccelerator utilization property
- **AND** it does not read temperatures, storage, network, battery, or display state
- **AND** IOAccelerator services are discovered once rather than rescanned on every sample
- **AND** the sampler does not launch a helper process or create concurrent repeating tasks beyond its single timer
- **AND** the status image is redrawn only when a metric crosses a five-percent gauge step, quota changes, or appearance changes.

### Requirement: Stable Menu Bar Rendering
The menu bar label SHALL avoid continuously animated SwiftUI views.

#### Scenario: App runs in the menu bar
- **WHEN** Vitals is launched
- **THEN** the menu bar status item remains visible and stable
- **AND** the app does not disappear due to menu bar label rendering.

### Requirement: Status Item Popover
The menu bar status item SHALL open the monitor panel popover on primary click.

#### Scenario: User clicks the status item
- **WHEN** the user clicks the status item
- **THEN** the monitor panel popover opens from the status item.

#### Scenario: User clicks outside the popover
- **WHEN** the monitor panel popover is open
- **AND** the user clicks another app, the desktop, or another system area
- **THEN** the popover closes using the native popover transient lifecycle.

#### Scenario: Popover closes
- **WHEN** the transient popover finishes closing
- **THEN** its hosted SwiftUI panel is released
- **AND** hidden panel animations do not continue consuming rendering resources.

### Requirement: Efficient Quota Stream Lifecycle
Codex quota requests SHALL use bounded, cancellable app-server processes without sustained idle streams or file-descriptor wakeups.

#### Scenario: App-server writes diagnostics or closes a pipe
- **WHEN** the local Codex app-server writes to standard error or reaches end-of-file
- **THEN** Vitals drains or detaches the corresponding file handle
- **AND** the request terminates without a busy event loop
- **AND** periodic polling remains the normal schedule.

#### Scenario: Direct build app-server stream is unavailable
- **WHEN** the official installed app-server cannot return a current quota snapshot
- **THEN** Vitals shows a synchronization failure and retains any prior snapshot with its original timestamp
- **AND** it does not inspect historical session logs or authentication files as a fallback.

### Requirement: On-Demand Hardware Sampling
Vitals SHALL only run high-frequency hardware sampling while the monitor panel is visible.

#### Scenario: Monitor panel visibility changes
- **WHEN** the monitor panel opens
- **THEN** Vitals immediately samples all visible hardware metrics and starts their normal refresh schedule
- **WHEN** the monitor panel closes
- **THEN** Vitals stops the hardware refresh timer and clears queued sampling work
- **AND** only the independent low-frequency CPU, GPU, and memory menu-bar sampler may continue
- **AND** an already-running sampling pass may finish safely.

### Requirement: Authoritative Current Quota
When selected, the Direct build SHALL query the installed Codex app-server account/rateLimits/read every 60 seconds and on opening the panel with a 10-second cooldown. It SHALL discover current nested CodexCLI app bundle executable locations. Historical session logs SHALL NOT overwrite live account data.

#### Scenario: Weekly-only and reserve quotas
- **WHEN** Codex reports one weekly window and an independent base_model_inference bucket
- **THEN** the main ring shows the Codex weekly remaining percentage
- **AND** the tooltip separately reports reserve-model quota and available reset credits and service-reported ordinary-usage restrictions
- **AND** an absent short-term window is omitted from the tooltip.

#### Scenario: Service temporarily unavailable
- **WHEN** a live refresh fails
- **THEN** the last successful values retain their original update timestamp and show an explicit synchronization failure
- **AND** older snapshots never replace newer snapshots
- **AND** an unrelated model bucket is never substituted for the main Codex quota.

#### Scenario: System appearance or wake changes
- **WHEN** system appearance changes or the Mac wakes
- **THEN** the menu bar refreshes its appearance or metrics and requests current quota after wake.


### Requirement: Multi-Service Quota Model and Safety
Providers SHALL produce separate QuotaSnapshot/QuotaWindow values with scope, timestamp and typed failure state. Snapshots SHALL replace whole provider results, never merge unrelated accounts, buckets or services. Changing CLI/key SHALL clear its previous snapshot. Service names, live values, resets and failure states SHALL be available in tooltip and VoiceOver. Missing, failed, old or reset-window data SHALL render gray dashed arcs instead of fabricated zero/full percentages; last-success readings SHALL retain original timestamps in settings.

OpenRouter SHALL query only official `https://openrouter.ai/api/v1/key` with a user-provided key stored in Vitals-owned Keychain. It SHALL disclose key budget rather than account balance. Server remaining SHALL take precedence, clamped to the declared cap; otherwise only matching daily/weekly/monthly consumption (including matching BYOK consumption when required) or lifetime usage for a nonresetting cap may establish a percentage. Missing cap or incomplete period counters SHALL NOT generate a percentage. Known UTC boundaries/expiry SHALL invalidate old readings.

Codex/OpenRouter SHALL default to 60/300-second refresh, a 10-second manual cooldown, per-service mutual exclusion, timeout/offline/authentication/rate-limit distinctions, Retry-After plus exponential backoff, and no automatic authentication retry loop. Deselection/key removal/app quit SHALL cancel corresponding work and invalidate late results. No cookies, external keychain/auth/config/history extraction, model generation, reset-credit consumption or purchase operations SHALL be introduced. Claude SHALL remain explicitly unavailable. App Store startup/UI SHALL omit these integrations.


### Requirement: Resilient Local Codex Discovery
The Direct client SHALL prefer the vendor launcher `Contents/Resources/codex-cli/bin/codex` in ChatGPT.app or Codex.app, retain nested CodexCLI.app and legacy Resources/codex fallbacks, and search system and current-user Applications locations before common CLI installations. Selected explicit paths SHALL be validated as executable nondirectories; a removed CLI SHALL report missing CLI rather than an unspecified connection failure. Communication SHALL remain newline-delimited JSON-RPC over owned process stdin/stdout using initialize, initialized and account/rateLimits/read; no port scanning, experimental WebSocket transport, token extraction or generated model task SHALL be introduced. Settings SHALL identify disabled background monitoring separately from connection/error state, and user-selected disabled preferences SHALL remain valid.
