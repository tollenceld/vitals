# API and distribution review

Reviewed against the working source on 2026-10-26. This is a source and build-boundary review, not an Apple review decision or a complete security/legal certification.

## Interface inventory

| Area | Interfaces and data | Distribution / limits |
| --- | --- | --- |
| UI, status item, glass | SwiftUI, AppKit `NSStatusItem`, `NSPopover`; availability-guarded macOS 26 glass; native older-system material | Both; macOS 15+, arm64. No private view-hierarchy manipulation. |
| CPU / memory / uptime | Darwin/Mach host counters, `getloadavg`, `sysctl`, `KERN_BOOTTIME`, Foundation | Both; system counters are local. Some pressure/sysctl keys are OS-specific and may fail. |
| GPU | Public IOKit registry enumeration of `IOAccelerator`, `PerformanceStatistics` | Both; the API is public, but driver property names, units and availability are undocumented. Optional readings are not guaranteed across hardware/OS releases or App Review. |
| Network counters / local IP | `getifaddrs`, `getnameinfo`, interface counters | Both; local interface selection is not proof of the route used by any particular application. No packet capture, network extension, `nettop` or shell helper. |
| Public egress IP | Foundation `URLSession`, ephemeral HTTPS request to `https://api64.ipify.org?format=json`, Darwin `inet_pton` | Both; manual only. Public service, no key. One IPv4 **or** IPv6 result for that request; provider/network availability is external. Uses standard TLS, no certificate override, rejects redirects, maximum 4096 response bytes, 8s request / 10s resource timeout. Does not assert that all apps share the result. |
| Battery / power | Public IOKit Power Sources API, optional `AppleSmartBattery` registry properties including `PowerTelemetryData` | Both; extended power/health/temperature keys are undocumented hardware schemas, not public guarantees. Estimates remain labelled. No battery write operations. |
| Storage / cleanup | Foundation volume metadata / lazy DirectoryEnumerator, security-scoped URLs, NSOpenPanel, NSFileCoordinator, `trashItem`; CryptoKit SHA-256 of metadata | Both; sandbox grants user-selected read/write access. No privileged helper, shell deletion, automatic empty-Trash or permission bypass. Metadata and paths remain local. |
| Login item | `SMAppService.mainApp` | Both; public ServiceManagement capability controlled by the user. |
| CPU/GPU temperature | Dynamically loaded `/usr/lib/libIOReport.dylib`, `IOReport*` symbols and channel names | **Direct only**; undocumented private interface. May disappear or change; no entitlement or SDK contract guarantees access. No private Apple binary is redistributed. App Store compiles a no-op thermal reader. |
| Fan RPM | IOKit `IOServiceOpen` / `IOConnectCallStructMethod` with AppleSMC user-client structures and keys | **Direct only**; generic IOKit calls are public, but AppleSMC protocol is undocumented. Read-only monitoring; no fan speed control. Unsupported hardware must report unavailability. |
| Display controls | `IOAVService*`, `CoreDisplay_DisplayCreateInfoDictionary`, `DisplayServicesGet/SetBrightness`, DDC/CI | **Direct only**; several macOS transport/brightness entry points are private. Hardware support is checked; brightness/volume/contrast changes affect real displays. DDC/CI itself does not make Apple's transport API public. Private frameworks are linked from the OS, never copied into the repository or app. |
| Codex quota | Installed Codex executable, official `app-server` JSON-RPC `account/rateLimits/read` | **Direct only** execution. No embedded Codex executable, token extraction, auth-file reading or historical session-log fallback. Requires the user's separately installed and authenticated Codex. Upstream schema/path changes can break discovery. |
| OpenRouter quota | Foundation ephemeral URLSession, fixed official HTTPS GET `/api/v1/key`; Security SecItem APIs, Vitals-owned generic password only | **Direct only** UI/startup. User-provided key budget, not account balance. No redirects, cookie/OAuth readers, generation, purchases or activity-history queries. UTC reset-period and BYOK counters must match before fallback can create a percentage. |
| Claude quota | No automatic integration | Explicitly unavailable; no credential/config/log access or status-line setup. |

## Target boundaries

`Vitals` keeps App Sandbox enabled. Its entitlements permit outbound network connections and user-selected read/write files; no private entitlement, root helper or full-disk-access request is introduced. `VitalsDirectOnly` sources and private framework links belong only to `VitalsDirect`. Fan and IOReport implementations are conditionally compiled under `DIRECT_DISTRIBUTION`; display controls also require `DISPLAY_CONTROL`.

The Direct hardware functions are intentionally retained. Source publication under a permissive license does not turn undocumented macOS APIs into supported APIs. Keep these limitations visible in issues and releases. The sandbox target excludes the private hardware implementations, but its optional driver-property metrics still require hardware testing and individual App Review assessment. Calling it the “App Store target” describes configuration, not approval.

## Privacy and manifest

See [PRIVACY.md](../PRIVACY.md). The manifest declares no tracking or app-operated analytics collection. It includes disk-space display (`85F4.1`), own-app preferences (`CA92.1`), and user-authorized file metadata (`3B52.1`). Apple's current required-reason guidance enumerates iOS/iPadOS/tvOS/visionOS/watchOS; these declarations are retained as accurate documentation for the macOS app. `KERN_BOOTTIME` is not the listed `systemUptime` / `mach_absolute_time` API; no unrelated timer-only reason is asserted for displaying system uptime. Reassess the manifest and App Store privacy answers whenever APIs, providers or data use change.

## Licensing and publication

- First-party code is offered under the repository [MIT license](../LICENSE). Display-control references/adaptations retain the [MonitorControl notice](../Vitals/Resources/ThirdPartyNotices.txt), also copied into the app bundle.
- The project has no third-party Swift package dependency and does not vendor Apple SDK/private-framework binaries. SF Symbols and system fonts are used through OS APIs; they are not redistributed as a separate font/symbol library.
- The IP API is an external service, not vendored code. Its documented public endpoint and current service policies can change; no uptime, logging or risk-free guarantee is made on its behalf.
- Before publishing, the maintainer must confirm rights to the app icon, branding, contributed code and any historical assets. Repository contents alone cannot establish authorship. The review does not rewrite or certify historical Git objects; publishing existing history can expose previously committed files even after deletion at HEAD.
- Local build products, diagnostic screenshots, old UI explorations and desktop captures are excluded from the public working tree. Do not attach IP results, session logs, credentials, signing assets or personal paths to public issues.
- Release automation currently creates an ad-hoc-signed Direct build, not a Developer ID signed/notarized release. Developer ID signing and notarization require a maintainer-controlled release setup. Never commit those credentials.

## Primary references

- [Apple App Review Guidelines, 2.5.1](https://developer.apple.com/app-store/review/guidelines/#software-requirements): public APIs for App Store apps.
- [Apple App Sandbox](https://developer.apple.com/documentation/security/app-sandbox) and [network client entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.network.client).
- [Apple required-reason API guidance](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) and [API categories/reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype).
- [ipify API documentation](https://www.ipify.org/), universal IPv4/IPv6 endpoint.
- [Codex app-server protocol](https://github.com/openai/codex/tree/main/codex-rs/app-server).
- [MonitorControl source](https://github.com/MonitorControl/MonitorControl) and [license](https://github.com/MonitorControl/MonitorControl/blob/main/License.txt).


## Storage follow-up — 2026-10-30

Storage analysis now lives in Settings and does not automatically scan system root. Both distributions use the native picker to authorize the selected scope. Lazy enumeration, a serial executor, cooperative bounds, explicit permission failures and metadata-only validation replace the old eager directory listing and large visualization. CryptoKit is an Apple system framework, not a third-party binary dependency. Directory cleanup re-enumerates descendants and compares metadata signatures inside the coordinated operation before calling Trash; it does not claim to read or verify file contents or eliminate every possible filesystem race.

Public API references: [DirectoryEnumerator](https://developer.apple.com/documentation/foundation/filemanager/enumerator(at:includingpropertiesforkeys:options:errorhandler:)), [NSOpenPanel](https://developer.apple.com/documentation/appkit/nsopenpanel), [NSFileCoordinator](https://developer.apple.com/documentation/foundation/nsfilecoordinator), [FileManager Trash](https://developer.apple.com/documentation/foundation/filemanager/trashitem(at:resultingitemurl:)). Public API usage is a technical choice, not an Apple endorsement or an App Review approval.


### Quota algorithm provenance

The independent window normalizer and selected OpenRouter calculation/test fixtures are adapted from MIT CodexBar at `d8e55d39a83756e862b0db13a6b87bb8a898199e`; source paths, modifications and full upstream license are bundled in ThirdPartyNotices.txt. OpenRouter JS calculations were ported to Swift with stricter missing-period/BYOK handling, not installed as a runtime plugin. No ccusage dependency is added because local token costs do not establish remaining subscription quota. Current integration docs: [OpenRouter key information](https://openrouter.ai/docs/api/api-reference/api-keys/get-current-api-key), [official reset intervals](https://openrouter.ai/docs/api/api-reference/api-keys/update-keys). Merely using a documented API is not a guarantee of any provider's future compatibility, policy or App Review decision.


### Codex compatibility check — 2026-11-06

The locally installed CLI reports `0.167.0-alpha.3.2`. Its bundled launcher is `Contents/Resources/codex-cli/bin/codex`, forwarding to the nested CodexCLI binary. The nested path remains present, and both the official stdio protocol and rate-limit method still work; no changed network port was established. Discovery now prefers that launcher and retains earlier paths, including user Applications. A removed explicitly selected executable reports missing CLI. No additional authentication or model-generation operation was added.

The current [official App Server documentation](https://learn.chatgpt.com/docs/app-server) documents stdio as the default transport and `account/rateLimits/read` for ChatGPT rate limits. Its authentication section permits existing local/open-source app-server integrations to continue, recommends Sign in with ChatGPT for future migration, and excludes commercial/hosted use of app-server authentication. Vitals continues this local read-only integration; this is not a guarantee about future policy or account enforcement. No private endpoint, port scan, token/cookie extraction, login flow or reset-credit operation was used.
