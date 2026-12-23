import XCTest
@testable import TermiPad

final class CompanionLockPolicyTests: XCTestCase {
    private let start = ContinuousClock.now

    private func unlocked() -> CompanionLockPolicy {
        var policy = CompanionLockPolicy()
        policy.unlock()
        return policy
    }

    func testLockedAtLaunchUntilUnlocked() {
        XCTAssertTrue(CompanionLockPolicy().isLocked)
        XCTAssertFalse(unlocked().isLocked)
    }

    func testShortAbsenceDoesNotAskAgain() {
        var policy = unlocked()
        policy.didEnterBackground(at: start)
        policy.willEnterForeground(at: start + .seconds(30))
        XCTAssertFalse(policy.isLocked)
    }

    func testLongerAbsenceLocks() {
        var policy = unlocked()
        policy.didEnterBackground(at: start)
        policy.willEnterForeground(at: start + .seconds(31))
        XCTAssertTrue(policy.isLocked)
    }

    func testShortAbsencesDoNotAddUp() {
        var policy = unlocked()
        for offset in [0, 25, 50] {
            policy.didEnterBackground(at: start + .seconds(offset))
            policy.willEnterForeground(at: start + .seconds(offset + 20))
        }
        XCTAssertFalse(policy.isLocked)
    }

    func testLeavingAndReturningNeverUnlocks() {
        var policy = CompanionLockPolicy()
        policy.didEnterBackground(at: start)
        policy.willEnterForeground(at: start + .seconds(1))
        XCTAssertTrue(policy.isLocked)
    }
}
