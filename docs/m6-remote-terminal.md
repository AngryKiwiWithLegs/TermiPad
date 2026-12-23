# M6 remote terminal — see and operate a Mac terminal on the iPhone

**Status:** Implemented on the Mac and in the iPhone companion app. The phone protocol is tested over a real encrypted loopback connection, and the app in the iPhone simulator. Installing and pairing are in `docs/iphone-guide.md`. **Accepted on a real iPhone** on 2026-12-21 and 2026-12-23; only the case with the lock option turned off is still untried there (§7).

**User decision (2026-12-18):** operating a terminal remotely from the phone is an important feature; the phone must be able to show a terminal and operate it. This overturns the earlier "no PTY, no remote terminal" red line. Older design documents that still state that red line are historical; this document and the code are authoritative.

## 1. What it does

- The phone's **Terminals** tab lists the terminals TermiPad is running, opens a new login shell in the home folder, and ends or removes terminals.
- An open terminal is a full terminal (SwiftTerm): colours, full-screen programs, rotation, and a key bar with Esc, Ctrl, Tab, and arrows. It opens with the English keyboard (the globe key switches), and a button hides the keyboard.
- The Mac's **Remote Terminals** page shows the same sessions live. Mac and phone see and type into the same terminal.
- Launching a wall tool from the phone while today's remote window is open runs it in such a terminal, and the phone goes straight to it. With the window closed, a launch is confirmed on the Mac and opens in the preferred terminal app, as before. Clicking a tile on the Mac is unchanged.
- Windows the user opened in Terminal.app, iTerm, or Warp are **not** visible; only terminals started by TermiPad are.

## 2. Sessions on the Mac

| Part | Behaviour |
|---|---|
| `PseudoTerminalProcess` | The only file that calls `forkpty` (guarded by `verify-macos.sh`). The child inherits none of the app's files or sockets. Closing sends SIGHUP, then SIGKILL after 2 seconds. |
| `TerminalSession` | The last 256 KB of raw output with a running byte offset, in memory only. Nothing is written to disk, backups, or diagnostics. |
| `TerminalSessionService` | At most 8 running sessions; the last 5 ended ones stay readable. Quitting TermiPad ends the sessions. |

One hidden emulator per session answers the queries programs send to a terminal. Viewers never answer, so a program receives each answer once no matter how many screens show it. The terminal size belongs to whoever last attached, typed, or resized; the other viewers follow.

## 3. Protocol

All messages use the existing pairing, encryption, and revocation layer, over the LAN or the user's tailnet. New request fields are optional.

| Operation | Connection | Meaning |
|---|---|---|
| `listTerminals`, `openTerminal`, `closeTerminal` | One request, one reply | Manage the list. `openTerminal` is rate-limited. |
| `attachTerminal` | Stays open, two-way | Takes the byte offset to resume from; the Mac then pushes frames. |
| `terminalInput`, `terminalResize`, `closeTerminal` | On the attached connection | At most 16 KB of input per message. |

Frames from the Mac: `output` (offset + at most 8 KB), `size`, `ended` (exit code; none if ended by a signal), and `disconnected` (reason). The Mac sends the next frame only after the previous one was handed to the network, so a slow phone never blocks the program. After a drop the phone reconnects and continues at the exact byte; if that output has already been discarded, the screen is reset first. Input is accepted only while the connection is live and is never queued.

## 4. Security model

A terminal gives the phone everything the Mac user can do. These are the protections:

1. Only a paired device can connect. Pairing is confirmed on the Mac, and revoking a device disconnects its terminals at once.
2. Every terminal operation, every input, and every pushed frame requires **today's remote window**, opened on the Mac with Touch ID or the password. It ends at midnight, when closed by hand, when **Disconnect and Stop All Phones** turns pairing off, or when TermiPad quits, and it is never stored. **Paired Phones Only** only hides the pairing code: paired phones keep connecting and the window stays open. TermiPad remembers whether local network pairing is on (`TermiPad.localPairingEnabled`); after a restart it listens again for paired phones only, with no pairing code shown. Today's remote window is never restored.
3. Locking the Mac does **not** end remote access by default (user decision, 2026-12-19), because a Mac left alone locks itself. The cost: a paired phone that has passed Face ID or its passcode can still operate the locked Mac until midnight or until the window is closed. Turning off "Keep terminals available while the Mac is locked" before opening the window makes locking close it. Task console requests are still refused while the Mac is locked.
4. When the window ends, phones are disconnected; running programs keep running.
5. The companion app asks for Face ID or the passcode when it starts and when it returns after more than 30 seconds in the background. Until then the screen is covered and terminals stay disconnected. The screen is also covered in the app switcher.
6. No public port: the listeners are the LAN pairing service and the loopback listener behind Tailscale. Tailscale Funnel stays forbidden.

While the window is open, the Mac does not fall asleep from inactivity. Closing the lid still puts it to sleep.

### Known limits

- **Terminal output is not redacted.** Replacing text would corrupt the byte stream, so a secret printed in the terminal is visible on the phone. Redaction still applies to the task console.
- The companion app does not lock while it stays in the foreground, or when it returns within 30 seconds. On a phone without a passcode it cannot lock at all.
- With the lock option turned off, a Mac that locks itself when idle ends remote access until the window is opened again on the Mac.
- Programs in the terminal cannot read or write the clipboard on either device.

## 5. Language and dependency

On the Mac, the remote terminal text follows TermiPad's language setting. The phone app has no setting of its own: all of its text follows the iPhone's language, or the one chosen for the app in iOS Settings (`CompanionApp/zh-Hans.lproj`). Reasons sent by the Mac stay English in the protocol and are translated on the phone.

SwiftTerm (MIT) is pinned to 1.11.x. From 1.12 it compiles a Metal shader, which needs Xcode's separately installed Metal toolchain, and newer versions need newer Swift tools than CI may have.

## 6. Tests

`Tests/TermiPadTests/MobileSettingsTests.swift` checks that a hidden pairing code refuses every new phone, that hiding a tool from the phone withdraws its launch permission and its confirmation-free session, and that the Settings sections keep their size in both languages.

`Tests/TermiPadTests/RemoteTerminalTests.swift` covers output, input, resize, Control-C, exit codes, forced ending, descriptor isolation, limits, and the window gate, plus the phone protocol over an encrypted loopback connection: resume, flood, revocation, and closing the window.

## 7. Acceptance on a real iPhone

On 2026-12-21 (Mac time) with an iPhone 14 Plus on iOS 27.2.1 and the Mac on macOS 27.2.1; results as reported by the user and checked against the Mac log.

- [x] Pair on the same network, open today's remote window, open a terminal, and run a command.
- [x] Run a full-screen program (`top`), rotate the phone, and use the key bar (Control-C).
- [x] Turn Wi-Fi off and on during `seq 1 100000`; the phone ends at 100000.
- [x] On cellular only, through Tailscale, open a terminal and run `ls` (the Mac saw the connection arrive through `tailscale serve`).
- [x] Launch a wall tool from the phone; it opens in a terminal.
- [ ] With the lock option turned off, locking disconnects the phone at once (only the unit test `testWindowStaysOpenWhileLockedUnlessTurnedOff` covers it).
- [x] Lock the Mac while `top` runs on the phone: it keeps updating, and typing still works (2026-12-23).
- [x] Close the window, and revoke the device; each disconnects the phone at once (2026-12-23).
- [x] Pair a revoked phone again with Forget This Mac and Pair Again, then open a terminal (2026-12-23; before the button, a revoked phone kept retrying its old pairing and never reached the code screen).
- [x] Reinstall the phone app from Xcode (a new signature): it reconnects without pairing again (2026-12-23).
- [x] With a terminal open, leave the app for more than 30 seconds: Face ID is required. (The under-30-seconds case was not tried.)
- [x] The Mac's Remote Terminals page shows the same terminal, and typing there reaches the phone.
