// When the iPhone companion app asks for Face ID (docs/m6-remote-terminal.md §4). Pure logic, compiled into the
// companion app; it lives here so the macOS unit tests can cover it.

struct CompanionLockPolicy {
    /// Coming back within this time does not ask again.
    static let gracePeriod: Duration = .seconds(30)

    /// Locked at launch, until the user authenticates.
    private(set) var isLocked = true
    private var leftAt: ContinuousClock.Instant?

    /// The continuous clock also counts while the phone sleeps, and changing the phone's time does not affect it.
    mutating func didEnterBackground(at now: ContinuousClock.Instant = .now) {
        leftAt = now
    }

    mutating func willEnterForeground(at now: ContinuousClock.Instant = .now) {
        if let leftAt, now - leftAt > Self.gracePeriod { isLocked = true }
        leftAt = nil
    }

    mutating func unlock() {
        isLocked = false
    }
}
