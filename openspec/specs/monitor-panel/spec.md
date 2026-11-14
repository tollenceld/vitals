## Requirements

### Requirement: Continuous Native Glass Panel
The monitor SHALL use a single native NSPopover with a transparent SwiftUI content layer. On macOS 26+, the system popover SHALL supply Liquid Glass, including its arrow, corners, border treatments and shadow. Custom material backgrounds SHALL NOT be layered over that shell or clear the private ancestor view hierarchy. On macOS 15–25 the native popover material SHALL remain in use. The minimum OS SHALL remain macOS 15, with arm64-only builds.

A standalone inspection window SHALL use one NSGlassEffectView containing its hosted content on macOS 26+, or NSVisualEffectView with popover material and behind-window blending on earlier releases. Neither host SHALL use fixed gray, black, purple or other colored panel backgrounds. Reduce Transparency SHALL use opaque system semantic surfaces. Light/dark preference, Increase Contrast and Reduce Motion SHALL remain supported.

### Requirement: Unified Overview Rows
The panel SHALL be 320 pt wide, with 16 pt outer insets and 42 pt overview rows. Content SHALL use visible names, consistent 20 pt monochrome SF Symbols in a 24 pt column, aligned values and tabular digits. It SHALL NOT use independent metric cards, capsule fills, colored badges or decorative overview graphs.

Visible rows SHALL follow CPU, GPU, Direct-only fan, memory, storage, optional Direct-only display controls, network, then battery/footer. Configured module visibility SHALL remain supported. Storage SHALL be titled “磁盘” and show explicitly qualified available capacity. Fan SHALL show count and RPM, without capacity progress. Network SHALL show its name and complete upload/download rates, separated subtly. Network and footer sections SHALL have fine horizontal boundaries.

CPU, GPU and memory MAY show one neutral 1 pt progress line below their reading. Expanded headers SHALL hide that line. Progress SHALL use real available finite percentages, bounded to 0–100%, with no minimum width. Storage, fan, network and battery SHALL NOT show percentage bars. Memory pressure SHALL remain independent of occupied capacity, with small semantic warning indicators only when warranted.

### Requirement: Details on Demand
Each header SHALL independently toggle its details; multiple metrics MAY remain open. CPU SHALL first show three column groups: system/user/idle, 1m/5m/15m load, and cores/available cores/uptime. Fine horizontal and vertical separators SHALL organize these groups without a separate background. CPU and GPU SHALL NOT show a “更多信息” disclosure or history chart. Available temperature and source readings MAY appear directly as plain sensor rows below the primary detail groups; missing sensors SHALL NOT create an empty section.

All other details SHALL use plain grouped columns or full-width ledgers for long values. GPU hardware/resources/activity, per-fan readings, memory composition/cache/swap/pressure, network addresses and transfer statistics, battery health/thermal/power readings and external-volume summaries SHALL remain accessible. Power details SHALL map the sampler’s actual “系统功耗（估算）” field without silently dropping it.

Storage SHALL keep used/free/estimated reclaimable/total readings and a tooltip explaining reclaimable capacity. Format, writable state and the existing storage-analysis action SHALL remain available. Analysis and cleanup behavior SHALL remain unchanged.

Direct display controls SHALL use the same plain header and separators, native sliders and per-display groups. Existing hardware support handling SHALL remain intact. No display or fan functionality SHALL appear in App Store builds.

### Requirement: Independent Footer Actions
Battery SHALL show its native charge symbol, visible battery/power label and real percentage or power state. Low-charge warning color MAY apply to the symbol. Battery disclosure, Activity Monitor and Settings SHALL be independent hit targets, with subtle vertical separators around toolbar actions. Hidden battery and empty module configurations SHALL retain both actions.

### Requirement: Content-Sized Presentation
Details SHALL increase the complete native popover height and collapsing SHALL restore compact height, without moving the upper anchor or changing width. The host SHALL disable automatic preferred sizing and forward only distinct, finite, rounded geometry bounded to the available screen. Resize requests SHALL coalesce on the main queue and closed presentations SHALL NOT resize later ones. Scrolling SHALL occur only when natural content exceeds available screen height; ordinary disclosures SHALL NOT require a scrollbar. Preview and native panel SHALL share content and sizing behavior.

Hover and press SHALL use an untinted, transient native Liquid Glass control treatment on macOS 26+, with a native ultra-thin material fallback on macOS 15–25. Idle rows SHALL remain unframed. Reduce Transparency SHALL substitute a semantic opaque control surface; Increase Contrast SHALL preserve a clear boundary. The hover material SHALL extend 10 pt past both content edges, retaining a safe inset from the outer popover. Icons, text and chevrons SHALL have visible clearance inside the glass outline. The extension SHALL NOT change text columns, row geometry, toolbar hit regions or metric colors.

Disclosure SHALL use one native SwiftUI spring for the clipped detail reveal and resulting movement of subsequent rows. Expansion SHALL use a 0.48-second perceptual spring with 0.28 bounce, retaining layout overshoot above the final height while bounding opacity to 0–1. Collapse SHALL use a 0.34-second zero-bounce spring to avoid a second reveal at zero height. The detail content SHALL NOT stretch or scale; only its reveal space and following rows move. Chevron motion SHALL follow the same opening/closing spring. The uncompressed detail height SHALL be measured independently of the reveal frame. Collapsing SHALL retain the content through its animated reveal instead of removing it immediately. The native popover and preview window SHALL follow the measured reveal heights without starting an independent AppKit resize animation. The upper anchor SHALL remain stable. Reduce Motion SHALL apply the final layout immediately and disable hover and chevron motion. Closing the popover SHALL release hosted content and stop its high-frequency sampling.

### Requirement: Accessibility and Appearance Compatibility
VoiceOver SHALL expose metric name, reading, warnings, stable identifier and expanded/collapsed state. Primary actions SHALL support keyboard activation. Long readings and addresses SHALL remain readable without displacing aligned icons. Missing values SHALL be explicit and SHALL NOT invent progress or trends.

The panel SHALL always use neutral system semantic colors, independent of legacy balanced/vibrant settings. Only genuine warnings MAY introduce semantic color. The legacy color preference key SHALL remain readable for compatibility, while its selector SHALL be removed from settings. System/light/dark theme preferences SHALL remain available.

### Requirement: Manual Public Egress IP Detection
Network details SHALL distinguish the sampled local interface address from a manually detected public egress address. A visible action SHALL use Foundation URLSession over HTTPS to ipify's universal IPv4/IPv6 JSON endpoint. There SHALL be no automatic lookup on launch, sampling, expansion or timers, no API key, shell command, privileged helper, location lookup, or TLS exception.

The UI SHALL disclose the provider before the action. It SHALL explain that the result describes this app's request and may differ from other apps due to proxies, VPNs or per-app routing. It SHALL report one numeric IPv4 or IPv6 address, a check time or a recoverable error. Results SHALL remain in memory only, and SHALL NOT be logged or written to preferences. Requests SHALL reject redirects, enforce bounded response size and timeouts, deduplicate concurrent clicks and cancel when their view is released. Sandbox builds SHALL use the documented network-client entitlement.
