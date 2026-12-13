## ADDED Requirements

### Requirement: Local About Pane
The Settings About pane SHALL present local application identity only.

#### Scenario: Version displays current bundle version
- **WHEN** the Settings About pane is shown
- **THEN** the version text reads `CFBundleShortVersionString`
- **AND** displays it as `版本 {version}`.

#### Scenario: Version fallback when Bundle info unavailable
- **WHEN** `CFBundleShortVersionString` is unavailable or empty
- **THEN** the version text displays `版本 未知`.

#### Scenario: External update links are absent
- **WHEN** the Settings About pane is shown
- **THEN** it does not show GitHub links, release links, update check controls, or download update actions.

### Requirement: Native Settings Navigation
Settings SHALL use a native NavigationSplitView sidebar and grouped Forms with semantic system surfaces, without a custom colored background or stacked glass layers. The window SHALL use a stable 780 by 600 pt content size and a consistent “Vitals 设置” title. Its categories SHALL be General, Monitor Modules, Direct-only Quota Monitoring, Direct-only Displays, Storage Analysis, Tools and Privacy, and About. All pages SHALL scroll when needed without resizing the window during navigation. Native keyboard selection, accessibility labels, and system appearance/accessibility adaptations SHALL remain available. The stored selected-category key and existing general/modules/about values SHALL remain compatible; unknown or unavailable categories SHALL resolve to General.

### Requirement: Accurate General Preferences
General SHALL expose login-at-launch. Panel appearance SHALL follow the unified dark appearance defined in the color-scheme settings spec. The Settings window SHALL follow macOS appearance. Direct builds SHALL describe the existing system-use ring and Codex quota ring and the installed/authenticated Codex dependency with provider controls delegated to Quota Monitoring. The unused legacy status-indicator source selector SHALL NOT be exposed as a functioning current menu-bar customization; its persistence/model compatibility SHALL remain intact.

### Requirement: Flat Monitor and Display Preferences
Monitor Modules SHALL provide one aligned native switch per supported metric, in panel order, with a visible name and short explanation. Disk, network and power terminology SHALL match current features. Hiding all modules SHALL retain the panel's footer actions.

Direct-only display settings SHALL have their own category with a single enable switch, a display-scope section and a controls section. There SHALL be no nested “选项” disclosure or custom rotating chevron. When display controls are disabled, scope/control switches SHALL be disabled without changing their stored preferences. Unsupported controls SHALL continue to follow the existing hardware support checks. App Store builds SHALL omit the display category and fan option entirely.

### Requirement: Discoverable Tools and Privacy
Tools and Privacy SHALL route to the shared Storage Analysis settings category and explain reviewed Trash cleanup and local metadata processing. It SHALL explain the existing manual ipify HTTPS lookup, the app-specific proxy/VPN egress limitation and memory-only results. Direct builds SHALL describe local Codex quota access and opt-in OpenRouter key-budget queries using Vitals-owned Keychain storage, with Claude explicitly unavailable. Merely viewing Settings SHALL NOT perform an IP lookup or storage scan. About SHALL additionally identify the installed distribution and Apple Silicon/macOS support locally, without adding external update links.


### Requirement: Quota Monitoring Settings
Direct builds SHALL add 额度监测 immediately after 监控模块. Each supported provider SHALL show connection state, scope, windows/budget, last-success time, reset/expiry and manual refresh. Codex SHALL allow explicit CLI selection/reset. OpenRouter SHALL allow secure key connection, replacement and removal; the key SHALL NOT enter preferences/logs. Claude SHALL remain disabled with an explanation and SHALL NOT be probed or configured. Single/multiple/none ring selections SHALL apply immediately, preserve a Codex-only migration default, and stop deselected background work. Invalid old preferences SHALL NOT disable Codex; an explicit new empty selection SHALL hide the quota ring.
