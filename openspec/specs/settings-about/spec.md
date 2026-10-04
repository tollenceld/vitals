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
