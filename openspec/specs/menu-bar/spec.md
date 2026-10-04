## ADDED Requirements

### Requirement: Compact System And Quota Status-Bar Item
The Direct-distribution menu bar item SHALL render one compact concentric CPU/GPU/memory gauge followed by one equally sized long-term quota ring as the persistent status item.

#### Scenario: App Store build runs in the sandbox
- **WHEN** the sandboxed App Store target launches
- **THEN** it shows the neutral Vitals status icon
- **AND** it does not launch an external Codex executable
- **AND** it does not display quota placeholders for data the sandbox cannot access.

#### Scenario: Quota data is available
- **WHEN** Codex quota data is available
- **THEN** the single ring derives remaining percentage from the service-reported `usedPercent`
- **AND** it shows the weekly window when present, otherwise the longest additional window
- **AND** the short-term window is not rendered in the menu bar
- **AND** the tooltip identifies each window using its service-reported duration and reset time
- **AND** CPU, GPU, and memory usage appear as the outer, middle, and inner arcs of the left system gauge
- **AND** color-matched `C`, `G`, and `M` labels sit inside the system gauge's open side
- **AND** the system gauge uses the same open-ring visual language and footprint as the quota gauge without showing persistent percentages
- **AND** exact percentages remain available in the status-item tooltip.

#### Scenario: Only one quota window is available
- **WHEN** the current Codex bucket reports only a weekly-or-longer window
- **THEN** the long-term ring shows that remaining percentage
- **WHEN** the bucket reports only a shorter window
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
- **THEN** the long-term ring remains visible
- **AND** the value area displays a no-data placeholder.

#### Scenario: Light and dark appearance
- **WHEN** the system appearance changes
- **THEN** the meters and ring remain readable against the macOS menu bar.

### Requirement: Efficient Menu-Bar Metric Sampling
The persistent CPU, GPU, and memory gauges SHALL use one low-frequency sampling schedule and public Mach/IOKit data.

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
The Codex quota stream SHALL not create sustained file-descriptor wakeups while running in the background.

#### Scenario: App-server writes diagnostics or closes a pipe
- **WHEN** the local Codex app-server writes to standard error or reaches end-of-file
- **THEN** Vitals drains or detaches the corresponding file handle
- **AND** the stream terminates or reconnects without a busy event loop
- **AND** periodic polling remains available as a fallback.

#### Scenario: Direct build app-server stream is unavailable
- **WHEN** the official local app-server stream cannot return a quota snapshot
- **THEN** the Direct build reads the latest `token_count.rate_limits` event written by Codex under the user's local Codex session directory
- **AND** it polls only file metadata until that session changes
- **AND** a failed app-server stream uses a long reconnect backoff while local events continue refreshing
- **AND** unavailable quota windows remain visibly unknown instead of reusing or inventing a percentage.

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
The Direct build SHALL query the installed Codex app-server account/rateLimits/read every 60 seconds and on opening the panel with a 10-second cooldown. It SHALL discover current nested CodexCLI app bundle executable locations. Historical session logs SHALL NOT overwrite live account data.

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
