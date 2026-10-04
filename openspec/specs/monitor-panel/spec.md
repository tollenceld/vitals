## Requirements

### Requirement: Compact Instrument List
The popover SHALL be a 288 pt continuous neutral surface without a brand header, app name, “system monitoring” subtitle, live badge, persistent metric names, or independent metric cards. Every collapsed metric SHALL use a 40 pt single-line layout: semantic symbol, trend/meter, right-aligned value and disclosure. Names SHALL remain available through hover help and accessibility. Hover and expanded states MAY use a subtle neutral/tinted background, without scaling the click target.

CPU and GPU SHALL show actual history inline. Memory SHALL show a usage meter and percentage; only warning/critical OS pressure SHALL add visible status text. Storage SHALL show available capacity, a matching available-capacity meter, and a small “available” qualifier. Network SHALL show upload and download arrows with complete rates and units, without an interface-name heading. Battery SHALL show charge and a meter; its symbols SHALL distinguish charging/external power. Unknown data SHALL not generate fake graphs or progress.

### Requirement: Details on Demand
Metric details, hardware names, network addresses and interfaces, storage analysis and external volumes SHALL remain available on disclosure. Expanded details SHALL use compact grouped name/value rows without nested filled tiles. Long hardware names, addresses and source fields SHALL span the reading width. Grid column assignments SHALL depend on metric identity rather than changing value length. Multiple disclosures MAY remain open for comparison.

### Requirement: Content-Sized Native Panel
Expanding details SHALL grow the entire popover downward; collapsing SHALL restore the compact height. Six compact metrics SHALL occupy 288 × 276 pt including the toolbar. The hosting controller SHALL disable automatic preferred sizing and receive only distinct, finite, rounded final content heights. Resize requests SHALL coalesce, and requests from a closed presentation SHALL not resize a later popover. Preview resizing SHALL preserve its top edge rather than recentering.

Ordinary disclosure SHALL NOT require scrolling or show a scrollbar. Only when natural content exceeds the display's available height MAY the host cap its size and enable overflow scrolling as a screen-edge fallback; scrollbar indicators SHALL remain hidden. Footer actions SHALL move with content when the panel grows. Empty configurations SHALL retain an accessible Settings action.

### Requirement: Native Appearance and Stable Disclosure
The panel SHALL use system material over an adaptive system background, system primary/secondary text colors, SF Symbols, semantic accent colors, native linear progress indicators and native borderless toolbar buttons. Reduce Transparency SHALL use an opaque system background. Detail headings SHALL use secondary text rather than custom colored section styling; duplicated storage explanations SHALL move to contextual help.

Details SHALL insert/remove at their final intrinsic size. There SHALL be no interpolated disclosure-height animation feeding per-frame geometry back to AppKit. Small detail grids SHALL use eager layout. Chevron feedback MAY animate locally; Reduce Motion SHALL disable it. VoiceOver SHALL retain each metric's name, value, identifier and expanded/collapsed state. The actual menu-bar popover and native inspection window SHALL share the same host.

### Requirement: Honest History and Distribution
History SHALL start with real measurements; sampler failures SHALL not fabricate zero values. macOS 15+ and Apple Silicon compatibility, light/dark appearance and semantic color preferences SHALL be preserved. Fan/display features SHALL remain Direct-only, and display controls SHALL use the same compact row geometry. App Store sandbox requirements SHALL remain unchanged.
