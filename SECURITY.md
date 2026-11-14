# Security

Please report sensitive vulnerabilities through the repository's private vulnerability reporting page when the maintainer has enabled it. If unavailable, open an issue requesting a private reporting channel without disclosing exploit details, credentials, live IPs or personal files.

Include the affected commit/version, macOS version, distribution target and minimal reproduction with synthetic data. Never post Codex authentication/session files or signing material. No response-time or support-window commitment is implied.

The latest source is the basis for fixes. Direct builds intentionally use undocumented hardware interfaces; see [the API review](docs/API_AUDIT.md). These interfaces may stop working after OS/hardware changes. Sandbox boundaries, manual-only network lookup, standard TLS and reviewed Trash cleanup should be preserved when addressing reports.
