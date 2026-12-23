# TermiPad

[![macOS Xcode Build](https://github.com/AngryKiwiWithLegs/TermiPad/actions/workflows/macos-build.yml/badge.svg?branch=master)](https://github.com/AngryKiwiWithLegs/TermiPad/actions/workflows/macos-build.yml)

**TermiPad** is a native macOS app that turns the command-line tools you installed yourself into a searchable wall of icons you launch with one click. Its iPhone companion lets you launch those tools, follow tasks, and see and operate terminals on your Mac from your phone. Both are official parts of the product.

> This is a development build: there is no signed download and no published release yet. You build it yourself with Xcode. The repository is public, so never commit API keys or personal data.

- [What the Mac app does](#what-the-mac-app-does)
- [What the iPhone companion does](#what-the-iphone-companion-does)
- [Build and run](#build-and-run)
- [First use](#first-use)
- [Remote terminal](#remote-terminal)
- [Data, network, and permissions](#data-network-and-permissions)
- [Testing](#testing)
- [Project structure](#project-structure)
- [All documents](docs/README.md)

## What the Mac app does

| Page or feature | What you can do |
|---|---|
| **Tool library** | Click an icon to launch a tool. Search (the magnifier in the toolbar, or `⌘F`), filter by category, and right-click a tile to favorite, edit, or hide it. Rest the pointer on a tile for a short note on its purpose and how to start. |
| **Favorites, Recent, Hidden** | Separate sidebar lists. Recent is sorted by the last successful launch; copying a command does not count as a launch. |
| **Discover Tools** | Scans `$PATH` and common third-party install folders. New commands go to the **Review Inbox**, where you accept, ignore, or restore them; nothing reaches the wall by itself. A tool you delete can be found again by the next scan. |
| **Manual tools** | Add a tool by name, path, and command, and edit or delete it later. **Cancel** in the editor discards what you changed, except the working folder and custom image, which are saved when you choose them. |
| **Command templates** | Write `{{name}}` for anything to fill in. TermiPad asks for the values, shows the final command, and remembers them on this Mac. |
| **Working folder** | Choose a folder per tool; the command then starts there. If the folder is gone, TermiPad takes you to the editor instead of launching. |
| **Tool health** | Checks only that the recorded executable exists and may run. If not, the launch is blocked and you are offered the editor. |
| **Terminal choice** | Terminal.app, iTerm, Warp (opens it and copies the command), or copy only. |
| **Icons** | Built-in icons for known tools, a stable generated icon for others, a picker, or your own image. Nothing is downloaded. |
| **Menu bar and shortcuts** | Library `⌘1`, Favorites `⌘2`, Recent `⌘3`, Discover `⇧⌘D`, Add `⇧⌘N`, also in the **Tools** menu and the menu bar icon. They reopen the window if it is closed. |
| **Remote Terminals** | Terminals run by TermiPad, shared live with the paired phone. See [Remote terminal](#remote-terminal). |
| **Local Task Workbench** | Runs a fixed list of project tasks (`swift test`, `swift build`, `swift package describe`, `xcodegen generate`, the verification script, and an interaction demo) in a folder you registered, after you approve each one in a 15-minute review window. Tasks can be stopped and time out. |
| **Local MCP** | Off by default. Lets an agent on the same Mac list the fixed tasks and propose one for your review. It cannot approve or run anything. See the [MCP guide](docs/t2-local-mcp-user-guide.md). |
| **Project Discovery Preview** | Off by default. Reads a fixed public GitHub query when you refresh it. It installs nothing and adds nothing to your library. |
| **Install Review & Environment** | Shows the exact command for a few reviewed Homebrew formulas and hands it to your terminal only after you confirm. The environment report runs `--version` for six package managers when you click Check. |
| **Enrichment** | Off by default. Looks up a tool's GitHub README and can summarize it with your own AI service. It may add a description and a category; it never changes a command. |
| **Backup** | Export and import a JSON backup, with a preview before merging. Importing never deletes anything. |
| **Diagnostics** | Export or clear a local event log that contains only event types, times, terminal names, and counts. |
| **Update check** | Off by default. Asks this repository's GitHub releases only when you click; it never downloads or installs. See the [contract](docs/update-check-contract.md). |
| **Language and appearance** | English (default) and 简体中文; System, Light, and Dark. Both switch at once, from the 中文 | EN switch and the appearance menu in the toolbar, or from Settings. |

If the database cannot be opened, TermiPad leaves it untouched, opens an empty recovery library, and lets you import a backup.

## What the iPhone companion does

| Tab | What you can do |
|---|---|
| **Tools** | Pair with a Mac, see the tools you allowed for the phone, and launch one. |
| **Terminals** | List, open, operate, and end terminals on the Mac, with a key bar for Esc, Ctrl, Tab, and arrows, text size, and rotation. Needs today's remote window. |
| **Task Sessions** | Follow launches and tasks, answer a task's question, and stop a task. How much output is shown is set on the Mac. |
| **New Task** | Submit one of the fixed tasks for a project folder registered on the Mac. |

The app asks for Face ID or the passcode when it starts and after more than 30 seconds in the background. Its text follows the iPhone's language (English or Simplified Chinese). Installing, pairing, use away from home, and troubleshooting are in the [iPhone guide](docs/iphone-guide.md).

## Build and run

You need macOS 14 or later, a full Xcode, and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The project is developed with Xcode 26. The companion needs iOS 16 or later.

```bash
brew install xcodegen
cd TermiPad
xcodegen generate
open TermiPad.xcodeproj
```

In Xcode choose **TermiPad > My Mac** and press `⌘R`. Run `xcodegen generate` again after pulling changes.

The project signs with the maintainer's Apple team so that the Keychain keeps trusting a rebuilt app. If Xcode reports a missing certificate, choose your own team under **Signing & Capabilities**, or build without one:

```bash
xcodebuild -project TermiPad.xcodeproj -scheme TermiPad -destination 'platform=macOS' -derivedDataPath build CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build
```

Without a certificate macOS may ask again for Keychain access after each rebuild. The iPhone app always needs a team; see the [iPhone guide](docs/iphone-guide.md).

## First use

1. Read the welcome page and click **Get Started**.
2. Click **Discover Tools**, then accept what you want in the **Review Inbox**. System commands, Apple's developer tools, package managers, and background services are left out.
3. Choose your terminal in **Settings**.
4. Click a tool. The first time, macOS asks whether TermiPad may control Terminal.app or iTerm. If you decline, TermiPad copies the command instead; you can allow it later in **System Settings → Privacy & Security → Automation**.

Values you enter for `{{name}}` are quoted for the shell, so spaces and quotes cannot change the command. Example: `claude --model {{model}} {{prompt}}`.

The window opens in the left half of the main display the first time and then keeps the place you give it.

## Remote terminal

1. On the Mac, open **Settings** and turn on local network pairing. Pair the iPhone on the same Wi-Fi ([how](docs/iphone-guide.md#2-pair)). Pairing stays on after TermiPad restarts, for paired phones only. To use it away from home, also turn on remote access, which uses your own Tailscale network.
2. Before you leave, open **Today's Remote Window** with Touch ID or your password.
3. On the phone, open **Terminals**, start a terminal, and type. Launching a tool from the phone also opens it in a terminal.

The window closes at midnight, when you close it, when pairing is turned off, or when TermiPad quits. The Mac does not fall asleep by itself while it is open, but closing the lid still puts it to sleep.

**What you are allowing.** A terminal gives the phone everything you can do on the Mac, and its output is not redacted. The window stays open while the Mac is locked, so a paired phone that has passed Face ID or its passcode can operate the locked Mac. To end access whenever the Mac locks, turn off **Keep terminals available while the Mac is locked** before opening the window. Revoke a lost phone in Settings; it is disconnected at once.

Only terminals started by TermiPad appear, not windows of other terminal apps. The full design and security model are in [docs/m6-remote-terminal.md](docs/m6-remote-terminal.md).

**Status:** tested automatically, in the iPhone simulator, and on a real iPhone (2026-12-21 and 2026-12-23): same Wi-Fi and Tailscale, full-screen programs, a dropped Wi-Fi, a locked Mac, closing the window, revoking and pairing again, and reinstalling the phone app. Only the case with the lock option turned off is not yet tried on a real iPhone ([details](docs/m6-remote-terminal.md#7-acceptance-on-a-real-iphone)).

## Data, network, and permissions

- Tools, candidates, variable values, and tasks are stored only on this Mac. There is no account and no iCloud sync.
- API keys and phone pairing keys are stored only in the Keychain. They never enter backups or diagnostics.
- Backups leave out saved variable values unless you tick the option, and always leave out working folders, custom images, phone permissions, and tasks.
- Nothing goes online by itself. The optional connections are GitHub lookups, your AI service, project discovery, and the update check.
- Phone access is off until you turn it on. The Mac listens on the local network only while pairing is on, and for Tailscale only on an internal address. Nothing is open to the internet, and Tailscale Funnel is never used.
- A phone launch is confirmed on the Mac unless you allowed the tool for a session or opened today's remote window. Saved commands, paths, and variable values are never sent to the phone; a terminal is the exception, because it shows whatever is on its screen.
- Phone pairing writes technical events to `~/Library/Logs/termipad-pairing.log`.

## Testing

```bash
swift test                          # unit tests
./scripts/verify-macos.sh --skip-ui # plus source checks and the app build
./scripts/verify-macos.sh           # plus the macOS UI tests
```

The full script also needs no developer certificate. Its UI tests take over the mouse and keyboard for several minutes, so leave the Mac alone and the screen unlocked; they use in-memory data and neither your library nor your Keychain. macOS asks for your password or Touch ID before the first UI test; the account that runs them must stay on screen. They cover tools, discovery, backup and restore, diagnostics, working folders and icons, the task workbench, and a terminal, but not the launch in Terminal or iTerm, today's remote window, or a real iPhone. Logs, results, and screenshots go to `.verification/<time>/`.

The script builds only the Mac app. To check the companion:

```bash
xcodebuild -project TermiPad.xcodeproj -scheme TermiPadCompanion -destination 'generic/platform=iOS Simulator' build
```

GitHub Actions runs the Mac checks for pull requests and for pushes to `master`.

For a signed release, `scripts/release-build.sh` and `scripts/verify-release-artifact.sh` exist, but no Developer ID certificate is available yet; see [docs/release-build.md](docs/release-build.md).

## Project structure

```text
TermiPad/
├── Sources/                     # Mac app
│   ├── TermiPadApp, LaunchpadView, PreferencesView   # windows, library, settings
│   ├── ToolScanner, TerminalTool, CommandTemplate    # discovery, data, commands
│   ├── TerminalLauncher, ToolHealth                  # handing commands to a terminal
│   ├── BackupService, DataStoreRecoveryView          # backup and recovery
│   ├── TaskIntent*, TaskExecutionService, TaskPolicyWorkbenchView   # fixed tasks
│   ├── MCPStdIORuntime, TaskMCPBridge                # local MCP
│   ├── PseudoTerminalProcess, TerminalSessionService, RemoteTerminalView  # terminals
│   ├── MobilePairing*, PairedDeviceStore             # phone connection
│   └── RemoteAllowWindow, TailnetTunnelService       # daily window, Tailscale
├── CompanionApp/                # iPhone app; shares the protocol files in Sources/
├── Tests/                       # unit tests
├── UITests/                     # macOS UI tests
├── scripts/                     # verification and release scripts
├── docs/                        # see docs/README.md
└── project.yml                  # XcodeGen project definition
```

`Package.swift` builds the Mac sources for `swift test`; the apps are built from the generated Xcode project.

## License

TermiPad is released under the [MIT License](LICENSE). It uses [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT).
