# Privacy

Vitals processes system readings and storage analysis locally. It has no app-operated analytics, advertising, account service or telemetry backend. Current behavior is described below; external services have their own policies.

## Public IP detection

Opening network details does not send a request. Clicking **检测 IP** makes one HTTPS request to `api64.ipify.org`, the ipify public IP service. The service necessarily sees the connection's source IP and ordinary HTTPS request metadata. Vitals sends no system metrics, file paths, account tokens, device identifier or location query in that request. It does not claim control over the provider's operation or retention policies; see [ipify](https://www.ipify.org/).

The response is one IPv4 or IPv6 address observed for this app's request. System proxies, VPNs and per-app routing can produce different results for other apps or destinations. The displayed result and check time stay in memory for the panel's lifetime; Vitals does not save or log them. Requests use an ephemeral session with no persistent cookie/cache/credential storage, standard TLS, bounded time and response size, and no redirects. Failed checks can be retried manually. There is no periodic/background IP lookup or geographic lookup.

## Local monitoring and storage

CPU, GPU, memory, disk, network and power counters are sampled locally. Direct-only temperature, fan and display features use the system and hardware interfaces described in the [API review](docs/API_AUDIT.md). Changing display controls sends hardware commands only to the selected supported display.

Storage analysis starts only after selecting a folder, reads filesystem metadata, not file contents, and does not upload scan results. Directory cleanup compares in-memory hashes of descendant metadata (not file-content hashes). Sandboxed builds use the system picker and security-scoped access to user-selected locations. Direct builds can inspect locations allowed by the user's existing filesystem permissions. Cleanup requires review and uses the system Trash; it does not empty Trash automatically. Settings and display preferences are stored in the app's UserDefaults domain. System logs may record operational failures and hardware support details; review any diagnostics before sharing.

## AI quota integrations (Direct build)

Vitals starts the user's separately installed Codex `app-server` to request the authenticated account's current quota using its official local protocol. Codex controls its own authentication and any upstream requests. Vitals does not read Codex auth files, prompts or historical session logs and does not redistribute Codex. Quota values are held locally. The sandboxed target does not run quota integrations. Codex is selected by default; its official local quota operation runs once per minute while selected. A user-selected executable path can override common official installation locations. No login, generation, quota-reset-credit consumption or purchase operation is issued.

OpenRouter is opt-in. After the user enters an API Key, Vitals saves only that key in its own macOS Keychain generic-password item (`com.vitals.quota.openrouter`, account `api-key`), with device-local accessibility. It never searches another application's Keychain items. The key is not saved in UserDefaults, logs, source files or scan results. Replacing or removing it invalidates the previous in-memory snapshot. Background reads do not request a Keychain unlock dialog; if access is unavailable, the user can reconnect explicitly.

The key is sent only as an Authorization bearer header to the fixed official HTTPS endpoint [GET /api/v1/key](https://openrouter.ai/docs/api/api-reference/api-keys/get-current-api-key). This is a read-only request for the current key's spending budget, not the account's prepaid balance. OpenRouter sees the key, source IP and normal HTTPS metadata; its own policies apply. Requests use an ephemeral session without persistent cookies/cache/credential storage, standard TLS, no redirects, and bounded response size/time. There are no model requests, activity-history queries, account-balance queries, purchases or API-key creation operations. Selected OpenRouter monitoring refreshes every five minutes; saving a key or an explicit refresh may query once even if its ring is not selected.

Provider selections and the optional Codex CLI path are stored in local preferences. Deselecting a service stops its scheduled and active request; removing the OpenRouter key also stops its request. Manual refresh has a ten-second cooldown per service; rate limits honor Retry-After and backoff. Failed/old/reset readings do not appear as live ring percentages; previous snapshots retain their original timestamps in memory. Quit discards snapshots. Disabling all rings leaves the system-use gauge intact.

Claude is explicitly not connected. Vitals does not inspect its login/configuration files, subscription tokens, cookies, conversations or logs, and does not change its status-line configuration.

## Public reports

Do not publish live IP results, home-directory paths, session logs, tokens or signing files in screenshots or bug reports. See [SECURITY.md](SECURITY.md) for reporting sensitive findings. Recheck this document and App Store privacy disclosures before introducing another provider or data flow.
