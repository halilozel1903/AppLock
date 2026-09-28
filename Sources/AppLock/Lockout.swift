import Foundation

/// Retry limits for the in-app PIN, with an escalating lockout.
///
/// With the defaults, five wrong PINs lock the pad for 30 seconds. Every
/// further wrong PIN locks it again, for 1 minute, 5 minutes, 15 minutes and
/// then 1 hour each time. A correct PIN resets the counter.
public struct LockoutPolicy: Sendable, Hashable {
    /// Wrong PINs allowed before the first lockout. At least `1`.
    public var freeAttempts: Int
    /// Lockout durations in seconds, used in order. The last one repeats.
    /// Empty means wrong PINs never lock the pad.
    public var durations: [TimeInterval]

    public init(freeAttempts: Int = 5, durations: [TimeInterval] = [30, 60, 300, 900, 3600]) {
        self.freeAttempts = max(1, freeAttempts)
        self.durations = durations.map { max(0, $0) }
    }

    /// Five attempts, then 30 s, 1 min, 5 min, 15 min, 1 h.
    public static let `default` = LockoutPolicy()

    /// No lockout at all. Not recommended for anything sensitive.
    public static let unlimited = LockoutPolicy(durations: [])

    /// How long the pad locks after the `count`-th wrong PIN in a row, or `nil` for no lockout.
    public func lockoutDuration(afterFailedAttempts count: Int) -> TimeInterval? {
        let attempts = max(1, freeAttempts)
        guard count >= attempts, let last = durations.last else { return nil }
        let index = count - attempts
        return index < durations.count ? durations[index] : last
    }

    /// Wrong PINs left before the next lockout.
    ///
    /// After the first lockout every wrong PIN locks again, so this is `0` from then on.
    /// `nil` when the policy never locks.
    public func attemptsRemaining(afterFailedAttempts count: Int) -> Int? {
        guard !durations.isEmpty else { return nil }
        return max(0, max(1, freeAttempts) - count)
    }
}

/// Failed PIN attempts and the current lockout. Persisted so that relaunching
/// the app does not reset the counter.
public struct LockoutState: Sendable, Hashable, Codable {
    /// Wrong PINs in a row since the last correct one.
    public private(set) var failedAttempts: Int
    /// The pad accepts PINs again at this time.
    public private(set) var lockedUntil: Date?

    public init(failedAttempts: Int = 0, lockedUntil: Date? = nil) {
        self.failedAttempts = max(0, failedAttempts)
        self.lockedUntil = lockedUntil
    }

    /// Whether PIN entry is blocked at `now`.
    public func isLockedOut(at now: Date) -> Bool {
        guard let lockedUntil else { return false }
        return now < lockedUntil
    }

    /// Seconds until PIN entry is allowed again, `0` when it is allowed now.
    public func remaining(at now: Date) -> TimeInterval {
        guard let lockedUntil else { return 0 }
        return max(0, lockedUntil.timeIntervalSince(now))
    }

    /// Records a wrong PIN entered at `now` and starts a lockout when the policy says so.
    /// Attempts made while locked out are ignored.
    /// - Returns: The lockout duration that started, if any.
    @discardableResult
    public mutating func recordFailure(at now: Date, policy: LockoutPolicy) -> TimeInterval? {
        guard !isLockedOut(at: now) else { return nil }
        failedAttempts += 1
        guard let duration = policy.lockoutDuration(afterFailedAttempts: failedAttempts) else { return nil }
        lockedUntil = now.addingTimeInterval(duration)
        return duration
    }

    /// Records a correct PIN: the counter and any lockout are cleared.
    public mutating func recordSuccess() {
        failedAttempts = 0
        lockedUntil = nil
    }
}
