// M3 daily remote allow window (docs/m3-remote-allow-window-design.md).
// Before leaving in the morning the user opens "Today's Remote Window" once with Touch ID on the Mac, and that day's phone actions
// need no local confirmation — resolving the deadlock of "confirm every action while away from the Mac" (predicted in M2a §1).
// Red line: the window state is **pure process memory** and never written to disk (a long-lived confirmation-free credential never exists on disk);
// a new calendar day requires unlocking again; locking the Mac keeps the window open unless the user chose otherwise before opening
// it (M6, on by default); the Mac is the sole authority (zero protocol changes,
// the phone is unaware — after the window closes requests are simply rejected, with explicit receipt copy).
import Foundation

@MainActor
final class RemoteAllowWindow: ObservableObject {
    static let shared = RemoteAllowWindow()

    /// When the window was opened; nil = closed. Process memory, never written to disk.
    @Published private(set) var openedAt: Date?

    /// Maximum span of the window: until 24:00 of the same day (calendar-day boundary).
    static let dayBoundary: Calendar = .current

    var isOpen: Bool {
        guard let openedAt else { return false }
        // Invalid as soon as the calendar day changes (even if the app keeps running across midnight).
        return Self.dayBoundary.isDate(openedAt, inSameDayAs: Date())
    }

    /// Seconds remaining until 24:00 today (the UI shows "X hours remaining"); 0 when closed.
    var secondsRemaining: TimeInterval {
        guard isOpen, let openedAt else { return 0 }
        let endOf = Self.dayBoundary.startOfDay(for: openedAt)
            .addingTimeInterval(24 * 3600)
        return max(0, endOf.timeIntervalSince(Date()))
    }

    /// Open the window. authenticated=false is rejected outright — the caller is responsible for local authentication,
    /// this method does not authenticate (single responsibility: authentication is in the UI layer, the window only manages state).
    func open(authenticated: Bool, staysOpenWhileLocked: Bool = staysOpenWhileLockedByDefault, now: Date = Date()) {
        guard authenticated else { return }
        endHold()
        openedAt = now
        self.staysOpenWhileLocked = staysOpenWhileLocked
        // M6: an idle Mac would fall asleep and drop the phone. Closing the lid still puts it to sleep.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .idleSystemSleepDisabled, reason: "TermiPad remote window is open")
        // Attached terminals are long-lived, so midnight has to end them actively.
        let expiry = Timer(timeInterval: max(1, secondsRemaining), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
        RunLoop.main.add(expiry, forMode: .common)
        expiryTimer = expiry
        DiagnosticsStore.shared.record(.remoteAllowWindowOpened)
    }

    /// Close the window (user action / device revocation / pairing turned off).
    func close() {
        guard openedAt != nil else { return }
        openedAt = nil
        DiagnosticsStore.shared.record(.remoteAllowWindowClosed)
        endHold()
    }

    static let staysOpenWhileLockedKey = "TermiPad.remoteWindowStaysOpenWhileLocked"
    /// On unless the user turned it off (user decision, 2026-12-19): a Mac left alone locks itself, which would
    /// otherwise end remote access while the user is away.
    static let staysOpenWhileLockedByDefault = true

    /// Chosen when the window was opened, so changing it needs Touch ID again.
    private(set) var staysOpenWhileLocked = false
    private var activity: NSObjectProtocol?
    private var expiryTimer: Timer?

    /// Releases everything that only lives as long as the window, and drops phones attached to a terminal.
    private func endHold() {
        staysOpenWhileLocked = false
        expiryTimer?.invalidate()
        expiryTimer = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        if self === Self.shared {
            RemoteTerminalViewer.disconnectAll(reason: "Today's remote window was closed on the Mac.")
        }
    }

    /// Whether a locked Mac must refuse terminals and tool launches right now.
    var refusesBecauseLocked: Bool {
        MobileTaskConsoleService.isLoginSessionLocked() && !(isOpen && staysOpenWhileLocked)
    }

    /// Lock-screen hook: locking closes the window if the user turned off staying open (prevents "whoever steals the Mac cannot be locked out of your window").
    /// Diagnosed separately from the window-open event; repeated calls are harmless.
    func invalidateOnLock() {
        guard openedAt != nil, !staysOpenWhileLocked else { return }
        openedAt = nil
        DiagnosticsStore.shared.record(.remoteAllowWindowLocked)
        endHold()
    }

    /// Confirmation-free decision: called by the execution chain. Window open + same day = no local confirmation.
    /// T0 policy verification / lock-screen rejection / rate limiting / lifetime are **not part of this decision** — the caller's
    /// order is: lock-screen check → rate limit → T0 verification → confirmation tier (here).
    func allowsSkipConfirmation(now: Date = Date()) -> Bool {
        guard let openedAt else { return false }
        return Self.dayBoundary.isDate(openedAt, inSameDayAs: now)
    }
}
