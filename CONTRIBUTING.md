# Contributing

Vitals supports Apple Silicon Macs running macOS 15+. Build with Xcode 26 or later so the availability-guarded Liquid Glass APIs can compile. Open `vitals.xcodeproj`; no package installation is needed.

Read [AGENTS.md](AGENTS.md) for source organization and coding conventions. Keep `Vitals` sandboxed and keep undocumented hardware interfaces in `VitalsDirect` only. See [docs/API_AUDIT.md](docs/API_AUDIT.md) for existing interface limitations.

Use `./scripts/build_and_run.sh` or `./scripts/build_and_run.sh --direct` for local development. These launch the build product and do not replace `/Applications/Vitals.app`. A local installation must be replaced explicitly after quitting the installed app.

For a small view change, build the affected target and check the interaction. For model/service changes, run the relevant unit tests, for example:

```sh
xcodebuild test -project vitals.xcodeproj -scheme Vitals \
  -destination 'platform=macOS,arch=arm64' -only-testing:VitalsTests/PublicIPTests
```

Build both targets when changing entitlements, shared services or compilation flags. Run UI tests when changing visible workflows and a functioning macOS automation service is available. Tests must not contact the live IP provider by default. Keep specs under `openspec/` consistent with behavior.

Submit scoped commits/PRs with the problem, resulting behavior and relevant validation. Include sanitized UI captures when useful. Do not commit build caches, personal QA captures, credentials or signing certificates. New external code requires provenance and its license notice. `scripts/release.sh` commits, tags and pushes a release; it is a maintainer publishing action, not a local build command.
