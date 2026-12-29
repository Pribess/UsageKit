# Contributing to UsageKit

Thanks for your interest in contributing! This guide will help you get set up and make sure your changes land smoothly.

## Prerequisites

- macOS 14 (Sonoma) or later
- Xcode 15+ / Swift 5.9+
- Python 3 (for the mock server, included with macOS)

## Getting started

```sh
make app
```

This builds the release binary via Swift Package Manager, bundles it as a `.app`, and codesigns it. The app also embeds Sparkle for update checks.

## Project structure

```
Sources/UsageKit/
├── UsageKitApp.swift            # App entry point, menu bar setup
├── UsageService.swift           # OAuth, polling, API calls
├── UsageModel.swift             # API response types
├── UsageHistoryModel.swift      # History data types, time ranges
├── UsageHistoryService.swift    # Persistence, downsampling
├── UsageChartView.swift         # Swift Charts trajectory view
├── PopoverView.swift            # Main popover UI
└── MenuBarIconRenderer.swift    # Menu bar icon drawing
```

## Build commands

| Command | What it does |
|---------|-------------|
| `make build` | Release build via `swift build` |
| `make app` | Build + create `.app` bundle |
| `make zip` | Build + bundle + zip, then verify the release artifact |
| `make dmg` | Build + bundle + drag-to-Applications disk image, then verify it |
| `make notarize` | Sign and notarize the app bundle, then package/notarize the DMG |
| `make release-artifacts` | Build once, then create and verify both ZIP and DMG artifacts |
| `make verify-release` | Inspect the packaged ZIP and DMG artifacts for required resources/frameworks |
| `make install` | Build + install to `/Applications` |
| `make clean` | Remove build artifacts |

## Publishing releases

Releases are tag-driven. Pushing a `v*` tag triggers the GitHub Actions workflow that:

- builds the release app bundle once
- notarizes and staples the `.app` bundle
- produces both a ZIP (for Sparkle) and a DMG (for manual drag-to-Applications installs)
- notarizes and staples the DMG used by the Homebrew tap
- verifies the packaged artifacts before publishing
- uploads those exact artifacts to the GitHub Release
- reuses GitHub-generated release notes for both the release body and the Sparkle update entry
- generates a signed Sparkle appcast from that zip
- deploys the appcast to GitHub Pages

One-time repository setup:

1. Enable GitHub Pages with source `GitHub Actions`
2. Add the `SPARKLE_PRIVATE_KEY` repository secret
3. Set `HOMEBREW_TAP_TOKEN` to enable Homebrew updates.
4. Add the signing and notarization secrets:
   - `APPLE_DEVELOPER_ID_CERT_BASE64` (base64 of a password-protected .p12 containing one Developer ID Application certificate and its private key)
   - `APPLE_DEVELOPER_ID_CERT_PASSWORD` (the .p12 export password)
   - `APPLE_ID` (Apple Account email)
   - `APPLE_TEAM_ID` (developer team ID)
   - `APPLE_APP_SPECIFIC_PASSWORD` (an app-specific password for notarization)

The runner generates a temporary keychain password and selects the signing identity from the imported certificate.
Releases keep the bundle identifier from `macos/Resources/Info.plist`.

Local source builds intentionally leave `SUFeedURL` unset, so Sparkle stays disabled unless your packaging flow injects a feed URL. This prevents forks and dev builds from auto-updating to upstream releases.

Local notarization uses `macos/scripts/notarize.sh`. It accepts either:

- `NOTARYTOOL_KEYCHAIN_PROFILE`
- `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_SPECIFIC_PASSWORD`
- `NOTARYTOOL_KEY_PATH`, `NOTARYTOOL_KEY_ID`, optional `NOTARYTOOL_ISSUER`

To produce a notarizable local build, export:

- `CODESIGN_IDENTITY` with your full `Developer ID Application:` identity
- `CODESIGN_KEYCHAIN` if the certificate lives in a non-default keychain

To export the current private key from your local Keychain:

```sh
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account usagekit -x /tmp/usagekit.sparkle.key
gh secret set SPARKLE_PRIVATE_KEY < /tmp/usagekit.sparkle.key
```

## Testing with the mock server

A mock API server lets you test usage fetching and error handling against different scenarios without needing a real Anthropic account:

```sh
python3 scripts/mock-server.py --scenario extra
```

To connect the app to the mock server:

1. In `UsageService.swift`, change the endpoint:
   ```swift
   private let usageEndpoint = URL(string: "http://127.0.0.1:8080/api/oauth/usage")!
   ```
2. Add local networking to `Resources/Info.plist`:
   ```xml
   <key>NSAppTransportSecurity</key>
   <dict>
       <key>NSAllowsLocalNetworking</key>
       <true/>
   </dict>
   ```
3. Rebuild and run the app, then click Refresh.

This only mocks `GET /api/oauth/usage`. The current app still uses Anthropic’s real OAuth/browser flow unless you separately rewire the auth endpoints.

Available scenarios:

| Scenario | Description |
|----------|-------------|
| `normal` | Moderate usage (5h: 25%, 7d: 45%) |
| `high` | Near rate limit (5h: 85%, 7d: 92%) |
| `maxed` | Fully rate limited (100% / 100%) |
| `low` | Barely used (5h: 2%, 7d: 5%) |
| `extra` | Extra usage enabled ($52.30 / $280.00) |
| `extra_high` | Extra usage near limit ($94.50 / $100.00) |
| `per_model` | Per-model breakdown (Opus + Sonnet) |
| `all_features` | Everything: per-model + extra usage |
| `unauthenticated` | Returns 401 |
| `rate_limited` | Returns 429 with Retry-After |
| `error` | Returns 500 |

**Remember to revert the endpoint and Info.plist changes before committing.**

## Submitting changes

1. Fork the repo and create a branch from `main`
2. Keep PRs focused — one feature or fix per PR
3. Test your changes with the mock server when relevant
4. Make sure `make app` builds without errors
5. Open a pull request against `main`

### Code style

- Follow the existing conventions in the codebase
- SwiftUI views in separate files, one primary view per file
- Keep `UsageService` as the single source of truth for API state
- Keep dependencies minimal — Sparkle is the only third-party runtime dependency

## License

By contributing, you agree that your contributions will be licensed under the [BSD 2-Clause License](LICENSE).
