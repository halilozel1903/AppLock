import Foundation
import Testing
@testable import AppLock

@Suite("Lock policy state machine")
struct LockStateMachineTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func makePolicy(grace: TimeInterval = 0, privacy: PrivacyProtection = .blur, locksOnLaunch: Bool = true) -> AppLockPolicy {
        AppLockPolicy(gracePeriod: grace, locksOnLaunch: locksOnLaunch, privacyProtection: privacy)
    }

    /// Runs the phases iOS goes through when the user leaves for `seconds` and comes back.
    private func roundTrip(_ machine: inout LockStateMachine, away seconds: TimeInterval, policy: AppLockPolicy) {
        machine.handle(.willResignActive, policy: policy)
        machine.handle(.didEnterBackground(start), policy: policy)
        machine.handle(.willResignActive, policy: policy)
        machine.handle(.didBecomeActive(start.addingTimeInterval(seconds)), policy: policy)
    }

    // MARK: Launch

    @Test func launchLocks() {
        var machine = LockStateMachine()
        do {
            let changed = machine.handle(.launched, policy: makePolicy())
            #expect(changed)
        }
        #expect(machine.isLocked)
    }

    @Test func launchDoesNotLockWhenTurnedOffInPolicy() {
        var machine = LockStateMachine()
        do {
            let changed = machine.handle(.launched, policy: makePolicy(locksOnLaunch: false))
            #expect(!changed)
        }
        #expect(!machine.isLocked)
    }

    @Test func disabledNeverLocksOrHides() {
        var machine = LockStateMachine()
        let policy = makePolicy()
        machine.handle(.launched, policy: policy, isEnabled: false)
        machine.handle(.willResignActive, policy: policy, isEnabled: false)
        #expect(!machine.isObscured)
        machine.handle(.didEnterBackground(start), policy: policy, isEnabled: false)
        machine.handle(.didBecomeActive(start.addingTimeInterval(3600)), policy: policy, isEnabled: false)
        machine.handle(.lockRequested, policy: policy, isEnabled: false)
        #expect(!machine.isLocked)
        #expect(machine.backgroundedAt == nil)
    }

    // MARK: Grace period

    @Test func zeroGraceLocksAsSoonAsTheAppIsInTheBackground() {
        var machine = LockStateMachine()
        let policy = makePolicy(grace: 0)
        machine.handle(.willResignActive, policy: policy)
        #expect(!machine.isLocked)
        do {
            let changed = machine.handle(.didEnterBackground(start), policy: policy)
            #expect(changed)
        }
        #expect(machine.isLocked)
    }

    @Test func returningWithinTheGracePeriodStaysUnlocked() {
        var machine = LockStateMachine()
        let policy = makePolicy(grace: 60)
        roundTrip(&machine, away: 59, policy: policy)
        #expect(!machine.isLocked)
        #expect(machine.backgroundedAt == nil)
    }

    @Test(arguments: [60.0, 61, 3600])
    func returningAfterTheGracePeriodLocks(seconds: TimeInterval) {
        var machine = LockStateMachine()
        let policy = makePolicy(grace: 60)
        machine.handle(.didEnterBackground(start), policy: policy)
        #expect(!machine.isLocked)
        do {
            let changed = machine.handle(.didBecomeActive(start.addingTimeInterval(seconds)), policy: policy)
            #expect(changed)
        }
        #expect(machine.isLocked)
    }

    @Test func clockGoingBackwardsLocks() {
        var machine = LockStateMachine()
        let policy = makePolicy(grace: 300)
        roundTrip(&machine, away: -10, policy: policy)
        #expect(machine.isLocked)
    }

    @Test func graceStartsAtTheFirstBackgroundEvent() {
        var machine = LockStateMachine()
        let policy = makePolicy(grace: 60)
        machine.handle(.didEnterBackground(start), policy: policy)
        machine.handle(.didEnterBackground(start.addingTimeInterval(50)), policy: policy)
        #expect(machine.backgroundedAt == start)
        machine.handle(.didBecomeActive(start.addingTimeInterval(70)), policy: policy)
        #expect(machine.isLocked)
    }

    @Test func inactiveAloneNeverLocks() {
        var machine = LockStateMachine()
        let policy = makePolicy(grace: 0)
        machine.handle(.willResignActive, policy: policy)
        machine.handle(.didBecomeActive(start.addingTimeInterval(3600)), policy: policy)
        #expect(!machine.isLocked)
    }

    // MARK: Privacy

    @Test func contentIsHiddenWhileInactiveAndShownWhenActive() {
        var machine = LockStateMachine()
        let policy = makePolicy(grace: 60)
        machine.handle(.willResignActive, policy: policy)
        #expect(machine.isObscured)
        machine.handle(.didEnterBackground(start), policy: policy)
        #expect(machine.isObscured)
        machine.handle(.didBecomeActive(start.addingTimeInterval(1)), policy: policy)
        #expect(!machine.isObscured)
    }

    @Test func noPrivacyProtectionKeepsContentVisible() {
        var machine = LockStateMachine()
        let policy = makePolicy(grace: 60, privacy: .none)
        machine.handle(.willResignActive, policy: policy)
        machine.handle(.didEnterBackground(start), policy: policy)
        #expect(!machine.isObscured)
    }

    // MARK: Manual

    @Test func lockRequestAndUnlock() {
        var machine = LockStateMachine()
        let policy = makePolicy()
        do {
            let changed = machine.handle(.lockRequested, policy: policy)
            #expect(changed)
        }
        let lockedAgain = machine.handle(.lockRequested, policy: policy)
        #expect(!lockedAgain, "Already locked")
        machine.handle(.unlocked, policy: policy)
        #expect(!machine.isLocked)
    }

    @Test func disablingUnlocksAndForgets() {
        var machine = LockStateMachine()
        let policy = makePolicy(grace: 60)
        machine.handle(.lockRequested, policy: policy)
        machine.handle(.didEnterBackground(start), policy: policy)
        machine.handle(.disabled, policy: policy)
        #expect(machine == LockStateMachine())
    }

    @Test func policyDecidesFromElapsedTime() {
        let policy = makePolicy(grace: 30)
        #expect(!policy.shouldLock(backgroundedAt: start, now: start.addingTimeInterval(29.9)))
        #expect(policy.shouldLock(backgroundedAt: start, now: start.addingTimeInterval(30)))
        #expect(policy.shouldLock(backgroundedAt: start, now: start.addingTimeInterval(-1)))
        #expect(AppLockPolicy(gracePeriod: -5).gracePeriod == 0)
    }
}
