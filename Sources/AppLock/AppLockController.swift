import Foundation
import Observation
import SwiftUI

/// Locks the app and unlocks it with Face ID, Touch ID, the device passcode
/// or an in-app PIN.
///
/// Create one at the app root and attach it with
/// ``SwiftUICore/View/appLock(_:title:)``:
///
/// ```swift
/// @State private var appLock = AppLockController()
///
/// var body: some Scene {
///     WindowGroup {
///         ContentView()
///             .appLock(appLock)
///     }
/// }
/// ```
@MainActor
@Observable
public final class AppLockController {
    /// Whether App Lock is on. When off, the app never locks.
    public private(set) var isEnabled: Bool
    /// When to lock and how to unlock.
    public var policy: AppLockPolicy
    /// What biometrics can do on this device. Refreshed every time the app becomes active.
    public private(set) var capability: AuthenticationCapability
    /// `true` while the system Face ID / Touch ID prompt is up.
    public private(set) var isAuthenticating = false
    /// The number of digits of the in-app PIN, or `nil` when no PIN is set.
    public private(set) var pinLength: Int?
    /// Whether the lock screen shows the PIN pad instead of the biometrics button.
    public var isShowingPINPad = false
    /// Failed PIN attempts and the current lockout.
    public private(set) var lockout: LockoutState
    /// Increments on every wrong PIN, to trigger a shake or haptic.
    public private(set) var wrongPINCount = 0
    /// The result of the most recent biometric attempt.
    public private(set) var lastAuthenticationResult: AuthenticationResult? = nil

    private var machine = LockStateMachine()
    private var enteredPIN = ""
    @ObservationIgnored private var credential: PINCredential?
    @ObservationIgnored var pendingAutomaticPrompt = false

    private let authenticator: any Authenticator
    private let vault: PINVault
    private let now: @Sendable () -> Date

    /// - Parameters:
    ///   - policy: When to lock and how to unlock.
    ///   - authenticator: Face ID / Touch ID. Defaults to ``LocalAuthenticator``.
    ///   - store: Where the PIN and the lockout state live. Defaults to the Keychain.
    ///   - isEnabled: Whether App Lock starts switched on.
    ///   - now: The clock. Inject a controllable one in tests.
    public init(
        policy: AppLockPolicy = .default,
        authenticator: any Authenticator = LocalAuthenticator(),
        store: any SecretStore = KeychainSecretStore(),
        isEnabled: Bool = true,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        let vault = PINVault(store: store)
        let credential = vault.credential()
        self.policy = policy
        self.authenticator = authenticator
        self.vault = vault
        self.isEnabled = isEnabled
        self.now = now
        self.credential = credential
        self.pinLength = credential?.length
        self.lockout = vault.lockoutState()
        self.capability = authenticator.capability()

        if machine.handle(.launched, policy: policy, isEnabled: isEnabled && canLock) {
            prepareLockScreen()
        }
    }

    // MARK: - State

    /// Whether the lock screen covers the app.
    public var isLocked: Bool { machine.isLocked }

    /// Whether the content is hidden for privacy (app switcher) while the app is unlocked.
    public var isContentHidden: Bool { machine.isObscured && !machine.isLocked }

    /// Whether an in-app PIN is set.
    public var hasPIN: Bool { pinLength != nil }

    /// Whether there is any way to unlock. Without a PIN or biometrics / passcode, the app never locks.
    public var canLock: Bool { hasPIN || capability.canAuthenticate }

    /// The number of digits typed on the PIN pad.
    public var enteredDigitCount: Int { enteredPIN.count }

    /// Whether PIN entry is blocked after too many wrong PINs.
    public var isLockedOut: Bool { lockout.isLockedOut(at: now()) }

    /// Seconds until PIN entry is allowed again.
    public var lockoutRemaining: TimeInterval { lockout.remaining(at: now()) }

    /// Wrong PINs left before the next lockout, or `nil` when the policy never locks out.
    public var remainingAttempts: Int? {
        policy.lockout.attemptsRemaining(afterFailedAttempts: lockout.failedAttempts)
    }

    // MARK: - Lifecycle

    /// Feeds a scene phase change into the lock policy. The ``SwiftUICore/View/appLock(_:title:)``
    /// modifier calls this for you.
    public func scenePhaseChanged(to phase: ScenePhase) {
        switch phase {
        case .active: handle(.didBecomeActive(now()))
        case .inactive: handle(.willResignActive)
        case .background: handle(.didEnterBackground(now()))
        @unknown default: break
        }
    }

    /// Applies a lifecycle event.
    public func handle(_ event: AppLockEvent) {
        let becameActive: Bool
        if case .didBecomeActive = event {
            becameActive = true
            refreshCapability()
        } else {
            becameActive = false
        }

        if machine.handle(event, policy: policy, isEnabled: isEnabled && canLock) {
            prepareLockScreen()
        }
        if becameActive, isLocked {
            startAutomaticPromptIfNeeded()
        }
    }

    /// Locks now, for example from a "Lock" button.
    public func lock() {
        handle(.lockRequested)
    }

    /// Turns App Lock on or off. Turning it off unlocks immediately; only do
    /// that while the app is unlocked.
    public func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if !enabled {
            machine.handle(.disabled, policy: policy, isEnabled: false)
            enteredPIN = ""
            pendingAutomaticPrompt = false
        }
    }

    /// Asks the authenticator again what the device supports.
    public func refreshCapability() {
        capability = authenticator.capability()
    }

    // MARK: - Biometrics

    /// Shows the Face ID / Touch ID (or passcode) prompt and unlocks on success.
    ///
    /// - Returns: The result, or `nil` when no prompt was shown because the app
    ///   is unlocked, a prompt is already up, or biometrics are unavailable.
    @discardableResult
    public func unlockWithBiometrics() async -> AuthenticationResult? {
        guard isLocked, !isAuthenticating, capability.canAuthenticate else { return nil }
        isAuthenticating = true
        let result = await authenticator.authenticate(reason: policy.biometricReason)
        isAuthenticating = false
        lastAuthenticationResult = result

        switch result {
        case .success:
            if isLocked { unlock() }
        case .fallback:
            if hasPIN { isShowingPINPad = true }
        case .lockedOut, .unavailable:
            refreshCapability()
            if hasPIN { isShowingPINPad = true }
        case .cancelled, .failed:
            break
        }
        return result
    }

    // MARK: - PIN

    /// Shows the PIN pad on the lock screen.
    public func showPINPad() {
        guard hasPIN else { return }
        isShowingPINPad = true
    }

    /// Goes back from the PIN pad to the biometrics button.
    public func showBiometrics() {
        enteredPIN = ""
        isShowingPINPad = false
    }

    /// Types one digit on the PIN pad. The PIN is checked when the last digit is typed.
    public func enterDigit(_ digit: Int) {
        guard isLocked, let credential = self.credential, (0...9).contains(digit), !isLockedOut,
              enteredPIN.count < credential.length
        else { return }
        enteredPIN += String(digit)
        if enteredPIN.count == credential.length {
            unlock(withPIN: enteredPIN)
        }
    }

    /// Removes the last typed digit.
    public func deleteDigit() {
        guard !enteredPIN.isEmpty else { return }
        enteredPIN.removeLast()
    }

    /// Checks a complete PIN, for apps that bring their own PIN UI.
    /// - Returns: `true` when the PIN was right and the app unlocked.
    @discardableResult
    public func unlock(withPIN pin: String) -> Bool {
        enteredPIN = ""
        guard isLocked, let credential = self.credential else { return false }
        let date = now()
        guard !lockout.isLockedOut(at: date) else { return false }

        if credential.matches(pin) {
            lockout.recordSuccess()
            persistLockout()
            unlock()
            return true
        }
        lockout.recordFailure(at: date, policy: policy.lockout)
        persistLockout()
        wrongPINCount += 1
        return false
    }

    /// Validates and saves a new in-app PIN, replacing the old one.
    /// Only offer this while the app is unlocked.
    /// - Throws: ``PINError`` for a PIN the rules reject, or the store's error.
    public func setPIN(_ pin: String) throws {
        try PIN.validate(pin, rules: policy.pinRules)
        let newCredential = PINCredential(pin: pin)
        try vault.saveCredential(newCredential)
        credential = newCredential
        pinLength = newCredential.length
        lockout = LockoutState()
        persistLockout()
    }

    /// Removes the in-app PIN.
    public func removePIN() throws {
        try vault.removeCredential()
        credential = nil
        pinLength = nil
        isShowingPINPad = false
        enteredPIN = ""
    }

    // MARK: - Private

    private func unlock() {
        machine.handle(.unlocked, policy: policy, isEnabled: isEnabled)
        enteredPIN = ""
        isShowingPINPad = false
        pendingAutomaticPrompt = false
    }

    private func prepareLockScreen() {
        enteredPIN = ""
        isShowingPINPad = hasPIN && !capability.canAuthenticate
        pendingAutomaticPrompt = true
    }

    private func startAutomaticPromptIfNeeded() {
        guard pendingAutomaticPrompt else { return }
        pendingAutomaticPrompt = false
        guard policy.promptsBiometricsAutomatically, capability.canAuthenticate, !isShowingPINPad else { return }
        Task { await unlockWithBiometrics() }
    }

    private func persistLockout() {
        try? vault.saveLockout(lockout)
    }
}
