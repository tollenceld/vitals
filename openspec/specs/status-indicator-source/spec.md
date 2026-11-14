## Requirements

### Requirement: Legacy Status Source Compatibility
The current menu-bar presentation SHALL follow `menu-bar/spec.md`: Direct builds use the existing system-use gauge plus the quota ring, and sandbox builds use a neutral app icon. Settings SHALL NOT expose the former “状态指示 / 数据源” picker as a customization of these current icons.

The persisted `settings.statusIndicatorSource` and legacy `settings.ringSource` values SHALL remain readable. Existing Combined/CPU/GPU/Memory model decoding and load calculations SHALL remain compatible; this UI change SHALL NOT delete or reset stored preferences. The default retained value SHALL remain Combined. Legacy combined calculations SHALL continue to use CPU/GPU availability and memory pressure, not occupied-memory percentage. These compatibility calculations SHALL NOT recolor or replace the current menu-bar rings.
