import Foundation

/// How the app hides its content while it is in the app switcher
/// (scene phase `.inactive`) and in the background.
public enum PrivacyProtection: Sendable, Hashable {
    /// The content stays visible. The lock screen still appears when the app locks.
    case none
    /// The content is blurred behind a material with the app icon on top.
    case blur
    /// The content is replaced by an opaque cover with the app icon.
    case cover
}

/// Everything that decides when the app locks and how it can be unlocked.
public struct AppLockPolicy: Sendable, Hashable {
    /// How long the app may stay in the background before it locks.
    /// `0` locks as soon as the app enters the background.
    public var gracePeriod: TimeInterval
    /// Locks on a cold launch.
    public var locksOnLaunch: Bool
    /// What the app switcher shows.
    public var privacyProtection: PrivacyProtection
    /// Shows the Face ID / Touch ID prompt as soon as the lock screen becomes
    /// active, instead of waiting for a tap.
    public var promptsBiometricsAutomatically: Bool
    /// Retry limits and lockout durations for the in-app PIN.
    public var lockout: LockoutPolicy
    /// Which PINs ``AppLockController/setPIN(_:)`` accepts.
    public var pinRules: PINRules
    /// The reason shown in the system Face ID / Touch ID / passcode prompt.
    public var biometricReason: String

    public init(
        gracePeriod: TimeInterval = 0,
        locksOnLaunch: Bool = true,
        privacyProtection: PrivacyProtection = .blur,
        promptsBiometricsAutomatically: Bool = true,
        lockout: LockoutPolicy = .default,
        pinRules: PINRules = .default,
        biometricReason: String = "Unlock to access your data."
    ) {
        self.gracePeriod = max(0, gracePeriod)
        self.locksOnLaunch = locksOnLaunch
        self.privacyProtection = privacyProtection
        self.promptsBiometricsAutomatically = promptsBiometricsAutomatically
        self.lockout = lockout
        self.pinRules = pinRules
        self.biometricReason = biometricReason
    }

    /// Locks immediately, blurs the app switcher and allows five PIN attempts before a lockout.
    public static let `default` = AppLockPolicy()

    /// Whether an app that went to the background at `backgroundedAt` must be
    /// locked when it becomes active at `now`.
    ///
    /// A clock that went backwards (the user changed the time) always locks.
    public func shouldLock(backgroundedAt: Date, now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(backgroundedAt)
        return elapsed < 0 || elapsed >= gracePeriod
    }
}
