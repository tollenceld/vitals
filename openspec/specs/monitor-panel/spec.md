## Requirements

### Requirement: Continuous Native Glass Panel
The monitor SHALL use a single native NSPopover with a transparent SwiftUI content layer. On macOS 26+, the system popover SHALL supply Liquid Glass, including its arrow, corners, border treatments and shadow. Custom material backgrounds SHALL NOT be layered over that shell or clear the private ancestor view hierarchy. On macOS 15–25 the native popover material SHALL remain in use. The minimum OS SHALL remain macOS 15, with arm64-only builds.

A standalone inspection window SHALL use one NSGlassEffectView containing its hosted content on macOS 26+, or NSVisualEffectView with popover material and behind-window blending on earlier releases. Neither host SHALL use fixed gray, black, purple or other colored panel backgrounds. Reduce Transparency SHALL use opaque system semantic surfaces. Light/dark preference, Increase Contrast and Reduce Motion SHALL remain supported.

### Requirement: Unified Overview Grid
The panel SHALL be 320 pt wide, with 12 pt outer insets and 8 pt grid gutters, using concentric rounded-rectangle geometry (12 pt glass metric cells and 8 pt footer controls). Content SHALL use visible names, tabular digits and restrained icon sizing.

Visible modules SHALL follow a structured grid layout:
- Compute metrics (CPU, GPU, memory) SHALL sit in equal-width independent glass tiles arranged horizontally. Each tile SHALL use pure typographic hierarchy (label + prominent tabular percentage, without a redundant corner icon) above a 12-segment horizontal calibrated tick meter. Meter fill SHALL carry the semantic CPU orange, GPU blue and memory teal accents aligned with the menu bar gauges, shifting to warning/critical colors only when thresholds or memory pressure warrant it. Missing values SHALL leave all segments unlit rather than inventing progress.
- Hardware pair metrics (Direct-only fan and storage) SHALL sit in a symmetrical 2-column glass row when both are visible, or expand cleanly into a full-width glass card when only one is visible (such as storage in App Store builds). Storage SHALL be titled “磁盘” and show explicitly qualified available capacity. Fan SHALL show count and RPM, without a capacity bar.
- Optional Direct-only display controls and network SHALL render as full-width glass cards. Network SHALL show its name and complete upload/download rates separated subtly.
- Footer SHALL sit below a fine horizontal boundary, combining battery/power disclosure with independent rounded-square specular glass buttons for Activity Monitor and Settings. Configured module visibility SHALL remain supported.

### Requirement: Details on Demand
Each tile or card SHALL independently toggle its in-place details; multiple metrics MAY remain open. Compute and hardware pair details SHALL reveal in-place inside aligned 12 pt glass drawer cards directly beneath their grid row with a clear title header. CPU SHALL first show three column groups: system/user/idle, 1m/5m/15m load, and cores/available cores/uptime. Fine horizontal and vertical separators SHALL organize these groups. CPU and GPU SHALL NOT show a “更多信息” disclosure or history chart. Available temperature and source readings MAY appear directly as plain sensor rows below the primary detail groups; missing sensors SHALL NOT create an empty section.

All other details SHALL use plain grouped columns or full-width ledgers for long values. GPU hardware/resources/activity, per-fan readings, memory composition/cache/swap/pressure, network addresses and transfer statistics, battery health/thermal/power readings and external-volume summaries SHALL remain accessible. Power details SHALL map the sampler’s actual “系统功耗（估算）” field without silently dropping it.

Storage SHALL keep used/free/estimated reclaimable/total readings and a tooltip explaining reclaimable capacity. Format, writable state and the existing storage-analysis action SHALL remain available. Analysis and cleanup behavior SHALL remain unchanged.

Direct display controls SHALL use the same 12 pt glass card container, native sliders and per-display groups. Existing hardware support handling SHALL remain intact. No display or fan functionality SHALL appear in App Store builds.

### Requirement: Independent Footer Actions
Battery SHALL show its native charge symbol, visible battery/power label and real percentage or power state. Semantic healthy green or low-charge warning color MAY apply to the symbol. Battery disclosure, Activity Monitor and Settings SHALL be independent hit targets, with Activity Monitor and Settings rendered as rounded-square specular glass icon buttons. Hidden battery and empty module configurations SHALL retain both actions.

### Requirement: Content-Sized Presentation
Details SHALL increase the complete native popover height and collapsing SHALL restore compact height, without moving the upper anchor or changing width. Initial sizing SHALL use the visible grid sections and their compact dimensions. The host SHALL disable automatic preferred sizing and forward only distinct, finite, rounded geometry bounded to the available screen. Resize requests SHALL coalesce on the main queue and closed presentations SHALL NOT resize later ones. Scrolling SHALL occur only when natural content exceeds available screen height; ordinary disclosures SHALL NOT require a scrollbar. Preview and native panel SHALL share content and sizing behavior.

Inner glass cells SHALL use low-alpha translucent gradient fills with directional specular hairline borders on top of the single outer native Liquid Glass shell, avoiding nested `.glassEffect` calls that cause double-refraction tint artifacts on macOS 26+. Hover and expanded states SHALL lift cell luminosity and border specular contrast cleanly. Reduce Transparency SHALL substitute semantic opaque control surfaces; Increase Contrast SHALL preserve a clear boundary.

Disclosure SHALL use one SwiftUI animation for the clipped detail reveal and resulting movement of subsequent rows. Expansion SHALL use a 0.28-second cubic easing curve that accelerates promptly and decelerates into the open height. Collapse SHALL use a 0.34-second zero-bounce spring. Reveal height SHALL stay between zero and the measured detail height, and opacity SHALL stay between 0 and 1. The detail content SHALL NOT stretch or scale; only its reveal space and following rows move. Chevron motion SHALL follow the same opening and closing animations. The uncompressed detail height SHALL be measured independently of the reveal frame. Collapsing SHALL retain the content through its animated reveal instead of removing it immediately. The native popover and preview window SHALL follow the measured reveal heights without starting an independent AppKit resize animation. The upper anchor SHALL remain stable. Reduce Motion SHALL apply the final layout immediately and disable hover and chevron motion. Closing the popover SHALL release hosted content and stop its high-frequency sampling.

Reveal geometry SHALL use the same whole-point height increments as the popover host so overview cards above an expanding or collapsing drawer retain stable pixel alignment.

### Requirement: Accessibility and Appearance Compatibility
VoiceOver SHALL expose metric name, reading, warnings, stable identifier and expanded/collapsed state. Primary actions SHALL support keyboard activation. Long readings and addresses SHALL remain readable without displacing aligned icons. Missing values SHALL be explicit and SHALL NOT invent progress or trends.

The panel SHALL use adaptive system semantic text and surfaces paired with restrained telemetry accents aligned with the menu bar gauges, independent of legacy balanced/vibrant settings. Genuine warnings MAY elevate colors to semantic warning/critical tones. The legacy color preference key SHALL remain readable for compatibility, while its selector SHALL be removed from settings. System/light/dark theme preferences SHALL remain available.

### Requirement: Manual Public Egress IP Detection
Network details SHALL distinguish the sampled local interface address from a manually detected public egress address. A visible action SHALL use Foundation URLSession over HTTPS to ipify's universal IPv4/IPv6 JSON endpoint. There SHALL be no automatic lookup on launch, sampling, expansion or timers, no API key, shell command, privileged helper, location lookup, or TLS exception.

The UI SHALL disclose the provider before the action. It SHALL explain that the result describes this app's request and may differ from other apps due to proxies, VPNs or per-app routing. It SHALL report one numeric IPv4 or IPv6 address, a check time or a recoverable error. Results SHALL remain in memory only, and SHALL NOT be logged or written to preferences. Requests SHALL reject redirects, enforce bounded response size and timeouts, deduplicate concurrent clicks and cancel when their view is released. Sandbox builds SHALL use the documented network-client entitlement.
