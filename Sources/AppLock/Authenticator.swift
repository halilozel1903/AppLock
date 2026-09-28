import Foundation
import LocalAuthentication

/// The biometric sensor of the device.
public enum BiometryType: Sendable, Hashable {
    case none
    case touchID
    case faceID
    case opticID

    /// The SF Symbol for the sensor.
    public var symbolName: String {
        switch self {
        case .none: "lock.open.fill"
        case .touchID: "touchid"
        case .faceID: "faceid"
        case .opticID: "opticid"
        }
    }

    /// The user-facing name, like "Face ID". "Passcode" when there is no sensor.
    public var displayName: String {
        switch self {
        case .none: "Passcode"
        case .touchID: "Touch ID"
        case .faceID: "Face ID"
        case .opticID: "Optic ID"
        }
    }
}

/// What an ``Authenticator`` can do on this device right now.
public struct AuthenticationCapability: Sendable, Hashable {
    /// The biometric sensor, even when it is not enrolled.
    public var biometry: BiometryType
    /// Whether ``Authenticator/authenticate(reason:)`` can succeed at all.
    public var canAuthenticate: Bool

    public init(biometry: BiometryType, canAuthenticate: Bool) {
        self.biometry = biometry
        self.canAuthenticate = canAuthenticate
    }

    /// Nothing available.
    public static let unavailable = AuthenticationCapability(biometry: .none, canAuthenticate: false)
}

/// The outcome of one authentication attempt.
public enum AuthenticationResult: Sendable, Hashable {
    /// The user is who they claim to be.
    case success
    /// The user, the system or the app cancelled the prompt.
    case cancelled
    /// The user tapped the fallback button, for example "Enter PIN".
    case fallback
    /// The face or finger was not recognized.
    case failed
    /// Biometry is locked by the system after too many failures.
    case lockedOut
    /// Biometry is not enrolled, or the device has no passcode.
    case unavailable
}

/// Proves the user's identity. The default is ``LocalAuthenticator``;
/// inject a fake in tests, previews and screenshots.
public protocol Authenticator: Sendable {
    /// The current capability. Called when the app becomes active.
    func capability() -> AuthenticationCapability
    /// Shows the system prompt and waits for the user.
    func authenticate(reason: String) async -> AuthenticationResult
}

/// Face ID, Touch ID or Optic ID through the LocalAuthentication framework.
///
/// Needs `NSFaceIDUsageDescription` in the app's Info.plist on devices with Face ID.
public struct LocalAuthenticator: Authenticator {
    public enum Mode: Sendable, Hashable {
        /// Biometrics, falling back to the device passcode. Works on every device with a passcode.
        case biometricsOrDevicePasscode
        /// Biometrics only. The fallback button returns ``AuthenticationResult/fallback``,
        /// so your in-app PIN takes over.
        case biometricsOnly
    }

    public var mode: Mode
    /// The fallback button title. `nil` uses the system title, `""` hides the button.
    public var fallbackTitle: String?
    /// The cancel button title. `nil` uses the system title.
    public var cancelTitle: String?

    public init(mode: Mode = .biometricsOrDevicePasscode, fallbackTitle: String? = nil, cancelTitle: String? = nil) {
        self.mode = mode
        self.fallbackTitle = fallbackTitle
        self.cancelTitle = cancelTitle
    }

    var policy: LAPolicy {
        switch mode {
        case .biometricsOrDevicePasscode: .deviceOwnerAuthentication
        case .biometricsOnly: .deviceOwnerAuthenticationWithBiometrics
        }
    }

    public func capability() -> AuthenticationCapability {
        let context = LAContext()
        var error: NSError?
        let canEvaluate = context.canEvaluatePolicy(policy, error: &error)
        // `biometryType` is only valid after `canEvaluatePolicy`, and is set even when nothing is enrolled.
        return AuthenticationCapability(biometry: BiometryType(context.biometryType), canAuthenticate: canEvaluate)
    }

    public func authenticate(reason: String) async -> AuthenticationResult {
        let context = LAContext()
        context.localizedFallbackTitle = fallbackTitle
        context.localizedCancelTitle = cancelTitle
        do {
            let success = try await context.evaluatePolicy(policy, localizedReason: reason)
            return success ? .success : .failed
        } catch let error as LAError {
            return Self.result(for: error.code)
        } catch {
            return .failed
        }
    }

    static func result(for code: LAError.Code) -> AuthenticationResult {
        switch code {
        case .userCancel, .systemCancel, .appCancel:
            .cancelled
        case .userFallback:
            .fallback
        case .biometryLockout:
            .lockedOut
        case .biometryNotAvailable, .biometryNotEnrolled, .passcodeNotSet:
            .unavailable
        default:
            .failed
        }
    }
}

extension BiometryType {
    init(_ type: LABiometryType) {
        switch type {
        case .touchID: self = .touchID
        case .faceID: self = .faceID
        case .opticID: self = .opticID
        case .none: self = .none
        @unknown default: self = .none
        }
    }
}
