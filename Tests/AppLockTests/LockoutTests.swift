import Foundation
import Testing
@testable import AppLock

@Suite("Lockout backoff")
struct LockoutTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func durationsEscalateAndTheLastOneRepeats() {
        let policy = LockoutPolicy.default
        #expect(policy.lockoutDuration(afterFailedAttempts: 0) == nil)
        #expect(policy.lockoutDuration(afterFailedAttempts: 4) == nil)
        #expect(policy.lockoutDuration(afterFailedAttempts: 5) == 30)
        #expect(policy.lockoutDuration(afterFailedAttempts: 6) == 60)
        #expect(policy.lockoutDuration(afterFailedAttempts: 7) == 300)
        #expect(policy.lockoutDuration(afterFailedAttempts: 8) == 900)
        #expect(policy.lockoutDuration(afterFailedAttempts: 9) == 3600)
        #expect(policy.lockoutDuration(afterFailedAttempts: 50) == 3600)
    }

    @Test func attemptsRemainingCountsDownToTheFirstLockout() {
        let policy = LockoutPolicy(freeAttempts: 3, durations: [10])
        #expect(policy.attemptsRemaining(afterFailedAttempts: 0) == 3)
        #expect(policy.attemptsRemaining(afterFailedAttempts: 2) == 1)
        #expect(policy.attemptsRemaining(afterFailedAttempts: 3) == 0)
        #expect(policy.attemptsRemaining(afterFailedAttempts: 9) == 0)
        #expect(LockoutPolicy.unlimited.attemptsRemaining(afterFailedAttempts: 9) == nil)
    }

    @Test func invalidValuesAreClamped() {
        let policy = LockoutPolicy(freeAttempts: 0, durations: [-5])
        #expect(policy.freeAttempts == 1)
        #expect(policy.durations == [0])
        #expect(LockoutState(failedAttempts: -3).failedAttempts == 0)
    }

    @Test func unlimitedNeverLocks() {
        var state = LockoutState()
        for _ in 0..<100 {
            #expect(state.recordFailure(at: start, policy: .unlimited) == nil)
        }
        #expect(state.failedAttempts == 100)
        #expect(!state.isLockedOut(at: start))
    }

    @Test func fifthFailureLocksForThirtySeconds() {
        var state = LockoutState()
        for _ in 0..<4 {
            #expect(state.recordFailure(at: start, policy: .default) == nil)
        }
        #expect(!state.isLockedOut(at: start))
        #expect(state.recordFailure(at: start, policy: .default) == 30)
        #expect(state.isLockedOut(at: start))
        #expect(state.remaining(at: start.addingTimeInterval(10)) == 20)
        #expect(state.isLockedOut(at: start.addingTimeInterval(29.9)))
        #expect(!state.isLockedOut(at: start.addingTimeInterval(30)))
        #expect(state.remaining(at: start.addingTimeInterval(45)) == 0)
    }

    @Test func failuresDuringALockoutAreIgnored() {
        var state = LockoutState(failedAttempts: 4)
        state.recordFailure(at: start, policy: .default)
        #expect(state.recordFailure(at: start.addingTimeInterval(5), policy: .default) == nil)
        #expect(state.failedAttempts == 5)
        #expect(state.lockedUntil == start.addingTimeInterval(30))
    }

    @Test func nextFailureAfterALockoutLocksLonger() {
        var state = LockoutState(failedAttempts: 4)
        state.recordFailure(at: start, policy: .default)
        let later = start.addingTimeInterval(31)
        #expect(state.recordFailure(at: later, policy: .default) == 60)
        #expect(state.lockedUntil == later.addingTimeInterval(60))
    }

    @Test func successResets() {
        var state = LockoutState(failedAttempts: 6, lockedUntil: start.addingTimeInterval(60))
        state.recordSuccess()
        #expect(state == LockoutState())
        #expect(!state.isLockedOut(at: start))
    }

    @Test func stateSurvivesEncoding() throws {
        let state = LockoutState(failedAttempts: 7, lockedUntil: start)
        let data = try JSONEncoder().encode(state)
        #expect(try JSONDecoder().decode(LockoutState.self, from: data) == state)
    }
}
