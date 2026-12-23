## What this changes

## Why

## How it was checked
- [ ] `swift test`
- [ ] `./scripts/verify-macos.sh --skip-ui` (or the full script with UI tests)
- [ ] iPhone companion builds (`xcodebuild -scheme TermiPadCompanion -destination 'generic/platform=iOS Simulator' build`), if it changed
- [ ] On a real Mac or iPhone, if it changes pairing, remote access or terminals:

## Documents
- [ ] Documents that describe the changed behaviour are updated (the code is authoritative; see `docs/README.md`)

## Before you push
- [ ] No API keys, pairing codes, fingerprints, device names, IP or Tailscale addresses, or user names in the diff
