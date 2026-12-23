# iPhone companion: install, pair, and use

**Applies to:** the current code. The terminal feature has been tried on a real iPhone; what passed and what is still open is in [m6-remote-terminal.md](m6-remote-terminal.md) §7.

## 1. Install

You need a Mac with Xcode, an iPhone with iOS 16 or later, and an Apple ID. A free Apple ID is enough for your own phone.

1. In Xcode, open **Settings → Accounts** and sign in with your Apple ID.
2. On the iPhone, turn on **Settings → Privacy & Security → Developer Mode** and restart it.
3. Connect the iPhone by cable and trust the Mac.
4. In the project folder run `xcodegen generate`, open `TermiPad.xcodeproj`, and choose the **TermiPadCompanion** scheme and your iPhone.
5. Under **Signing & Capabilities** of the TermiPadCompanion target, choose your team. If the bundle identifier is taken, change it to one of your own.
6. Press `⌘R`. If iOS refuses to open the app, trust your developer profile in **Settings → General → VPN & Device Management**.

With a free Apple ID the app stops opening after 7 days; run it from Xcode again. The Mac app has no such limit.

## 2. Pair

The Mac and the iPhone must be on the same Wi-Fi, and the router must let devices see each other.

1. On the Mac, open **Settings → Mobile Companion** and click **Enable Local Network Pairing**. It shows a pairing code and a fingerprint.
2. On the iPhone, open the **Tools** tab, tap **Search for Nearby Macs**, and allow local network access.
3. Compare the fingerprint on both screens. Continue only if they are the same.
4. Enter the pairing code.

The phone must connect at least once every 30 days; otherwise pair again. If local network pairing was on when TermiPad quit, it comes back on by itself at the next launch, for paired phones only: no pairing code is shown until you choose **Accept New Phones**. While pairing is on, Settings shows two buttons:

- **Paired Phones Only** hides the pairing code. Phones you have already paired keep connecting, and today's remote window stays open. **Accept New Phones** shows a new code.
- **Disconnect and Stop All Phones** turns local network pairing off: every phone on your Wi-Fi is disconnected and today's remote window closes.

## 3. Choose what the phone may launch

No tool is visible to the phone at first. On the Mac, open **Settings** and find **Tools on the Phone**: it lists every tool, with a **Show** box and a **Launch** box. **Launch** can be ticked only for a tool that is shown, and clearing **Show** clears **Launch** too.

To set how often the Mac asks you to confirm, or the name and description the phone shows, right-click the tool, choose **Edit Tool**, and look under **Mobile Entry**. The confirmation choices are every time, once per 5 minutes, or once per 5 minutes for low-risk tools only.

## 4. Use it away from home

1. Install Tailscale on the Mac (with its command-line tool from Homebrew or in `/usr/local/bin`) and on the iPhone, and sign in to the same account on both.
2. On the Mac, turn on **Remote Access** in Settings. It stays on after a restart.
3. Connect once on the same Wi-Fi so the phone learns the Mac's Tailscale address. First pairing also works only on the same Wi-Fi.

The phone tries the local network first and then Tailscale.

## 5. Today's remote window

Open it on the Mac in Settings with Touch ID or your password. Until midnight, launches and tasks from the phone need no confirmation on the Mac, and the phone can use terminals. Read [what you are allowing](../README.md#remote-terminal) first.

## 6. When something does not work

| What you see | What to check |
|---|---|
| The phone finds no Mac | Same Wi-Fi, pairing turned on, local network access allowed in iOS Settings, and no client isolation on the router. |
| The phone finds the Mac but cannot connect, and `~/Library/Logs/termipad-pairing.log` shows nothing | The macOS firewall blocks TermiPad. In **System Settings → Network → Firewall → Options**, set TermiPad to **Allow incoming connections**. A newly built or newly signed TermiPad asks again; if nobody answers, it stays blocked. |
| "No tool has Show in Mobile Entry turned on" | Section 3. |
| Terminals cannot be opened | Today's remote window is closed, or the Mac was locked while the lock option is off. |
| No connection away from home | Tailscale is connected on both devices, the Mac is awake with its lid open, and the remote access line in Settings says it is ready. |
| Settings shows a red pairing error, and the log says `Address already in use` | Two copies of TermiPad are running (for example one in Applications and one built by Xcode), and both want the pairing port. Quit one of them. |
| The phone keeps saying the Mac closed the connection | The Mac revoked this phone, or it did not connect for 30 days. The Mac refuses without giving a reason, so the phone cannot tell. Tap **Forget This Mac and Pair Again** on the phone, choose **Accept New Phones** on the Mac, and enter the code. |

The Mac writes connection events to `~/Library/Logs/termipad-pairing.log`.

## 7. Lost phone

On the Mac, choose **Revoke this device** in Settings. Its connections and terminals end at once. To use a revoked phone again, tap **Forget This Mac and Pair Again** on it and pair as in section 2.
