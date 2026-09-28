import Foundation

/// Something that happened to the app, fed into ``LockStateMachine``.
public enum AppLockEvent: Sendable, Hashable {
    /// The app was launched from scratch.
    case launched
    /// The scene became inactive: the app switcher, Control Center, a system prompt.
    case willResignActive
    /// The scene entered the background at the given time.
    case didEnterBackground(Date)
    /// The scene became active again at the given time.
    case didBecomeActive(Date)
    /// The app asked to lock now, for example from a "Lock" button.
    case lockRequested
    /// The user authenticated.
    case unlocked
    /// App Lock was turned off.
    case disabled
}

/// The pure lock policy: no clock, no UI, no I/O.
///
/// ``AppLockController`` feeds scene phase changes into it; you can use it on
/// its own to drive a custom lock UI.
///
/// | Event | Effect |
/// | --- | --- |
/// | `launched` | Locks when `locksOnLaunch` |
/// | `willResignActive` | Hides the content (app switcher privacy) |
/// | `didEnterBackground` | Remembers the time, locks now when the grace period is `0` |
/// | `didBecomeActive` | Locks when the grace period has passed, shows the content |
/// | `lockRequested` | Locks |
/// | `unlocked` | Unlocks |
/// | `disabled` | Unlocks and forgets everything |
///
/// When `isEnabled` is `false`, no event locks the app or hides its content.
public struct LockStateMachine: Sendable, Hashable {
    /// Whether the lock screen covers the app.
    public private(set) var isLocked: Bool
    /// Whether the content is hidden for privacy (app switcher, background).
    public private(set) var isObscured: Bool
    /// When the app went to the background, or `nil` while it is in the foreground.
    public private(set) var backgroundedAt: Date?

    public init(isLocked: Bool = false, isObscured: Bool = false, backgroundedAt: Date? = nil) {
        self.isLocked = isLocked
        self.isObscured = isObscured
        self.backgroundedAt = backgroundedAt
    }

    /// Applies `event`.
    /// - Returns: `true` when this event locked an unlocked app.
    @discardableResult
    public mutating func handle(_ event: AppLockEvent, policy: AppLockPolicy, isEnabled: Bool = true) -> Bool {
        let wasLocked = isLocked
        let hidesContent = isEnabled && policy.privacyProtection != .none

        switch event {
        case .launched:
            backgroundedAt = nil
            if isEnabled && policy.locksOnLaunch {
                isLocked = true
            }

        case .willResignActive:
            isObscured = hidesContent

        case let .didEnterBackground(date):
            isObscured = hidesContent
            guard isEnabled else { break }
            // Keep the first timestamp: background -> inactive -> background must not restart the grace period.
            if backgroundedAt == nil {
                backgroundedAt = date
            }
            if policy.gracePeriod <= 0 {
                isLocked = true
            }

        case let .didBecomeActive(date):
            isObscured = false
            if isEnabled, let since = backgroundedAt, policy.shouldLock(backgroundedAt: since, now: date) {
                isLocked = true
            }
            backgroundedAt = nil

        case .lockRequested:
            if isEnabled {
                isLocked = true
            }

        case .unlocked:
            isLocked = false

        case .disabled:
            isLocked = false
            isObscured = false
            backgroundedAt = nil
        }

        return !wasLocked && isLocked
    }
}
