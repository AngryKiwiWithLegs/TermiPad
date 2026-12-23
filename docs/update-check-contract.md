# Update check contract

**Status:** Current. Implemented in `Sources/UpdateCheckService.swift`.

The check is off by default. After the user turns it on in **Settings → Update Checks**, TermiPad sends one request each time **Check for Updates** is clicked, and never at launch.

| Item | Rule |
|---|---|
| Source | Fixed: `https://api.github.com/repos/AngryKiwiWithLegs/TermiPad/releases/latest`. The user cannot enter another one. |
| Read | Only the release's tag name and page address. |
| Comparison | `major.minor.patch`; missing parts count as 0, a leading `v` and a pre-release suffix are ignored. A tag that is not a version is reported as new, so the user can look for themselves. The app's own version is `MARKETING_VERSION` in `project.yml`. |
| New version | Shown with **Open on GitHub**, which opens the release page in the browser. Only `https://github.com` pages are accepted. |
| No release yet | Says so. This is the present state of the repository. |
| Never | Downloading, installing, running, or verifying an update, or changing the app's signature. |
| Privacy | Diagnostics record only that a check succeeded or failed. |

Signing, notarization, and distribution are separate and described in `docs/release-build.md`.
