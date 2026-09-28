import CryptoKit
import Foundation

/// Why a PIN was rejected.
public enum PINError: Error, Sendable, Hashable {
    /// The PIN contains something other than the ASCII digits `0` to `9`.
    case nonDigit
    /// The PIN is shorter or longer than allowed.
    case invalidLength(allowed: ClosedRange<Int>)
    /// The PIN is too easy to guess, like `0000` or `1234`.
    case tooSimple
}

extension PINError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .nonDigit:
            "A PIN can only contain digits."
        case let .invalidLength(allowed):
            allowed.lowerBound == allowed.upperBound
                ? "A PIN must have \(allowed.lowerBound) digits."
                : "A PIN must have \(allowed.lowerBound) to \(allowed.upperBound) digits."
        case .tooSimple:
            "This PIN is too easy to guess."
        }
    }
}

/// Which PINs are accepted when one is set.
public struct PINRules: Sendable, Hashable {
    /// Allowed lengths, always within ``PIN/supportedLengths`` (4 to 6).
    public var allowedLengths: ClosedRange<Int>
    /// Rejects repeated digits (`1111`) and straight runs (`1234`, `9876`).
    public var rejectsSimplePINs: Bool

    public init(allowedLengths: ClosedRange<Int> = PIN.supportedLengths, rejectsSimplePINs: Bool = true) {
        self.allowedLengths = allowedLengths.clamped(to: PIN.supportedLengths)
        self.rejectsSimplePINs = rejectsSimplePINs
    }

    /// 4 to 6 digits, simple PINs rejected.
    public static let `default` = PINRules()
}

/// PIN validation helpers.
public enum PIN {
    /// The lengths the lock screen supports.
    public static let supportedLengths: ClosedRange<Int> = 4...6

    /// Checks `pin` against `rules`.
    public static func validate(_ pin: String, rules: PINRules = .default) throws(PINError) {
        guard pin.unicodeScalars.allSatisfy(isASCIIDigit) else {
            throw .nonDigit
        }
        guard rules.allowedLengths.contains(pin.unicodeScalars.count) else {
            throw .invalidLength(allowed: rules.allowedLengths)
        }
        if rules.rejectsSimplePINs, isSimple(pin) {
            throw .tooSimple
        }
    }

    /// Whether `pin` is one digit repeated (`0000`) or a straight run up or down (`1234`, `6543`).
    public static func isSimple(_ pin: String) -> Bool {
        let digits = pin.unicodeScalars.map { Int($0.value) - 48 }
        guard digits.count > 1 else { return true }
        let steps = Set(zip(digits, digits.dropFirst()).map { $1 - $0 })
        return steps == [0] || steps == [1] || steps == [-1]
    }

    static func isASCIIDigit(_ scalar: Unicode.Scalar) -> Bool {
        (48...57).contains(scalar.value)
    }
}

/// A stored PIN: a random salt and the SHA-256 digest of salt + PIN.
/// The PIN itself is never stored.
public struct PINCredential: Sendable, Hashable, Codable {
    /// Random bytes, unique per credential.
    public let salt: Data
    /// `SHA256(salt + UTF-8 PIN)`.
    public let digest: Data
    /// The number of digits, so the lock screen can show the right number of dots.
    public let length: Int

    /// Hashes `pin` with `salt`. Validate the PIN with ``PIN/validate(_:rules:)`` first.
    public init(pin: String, salt: Data = PINCredential.makeSalt()) {
        self.salt = salt
        self.digest = Self.digest(for: pin, salt: salt)
        self.length = pin.count
    }

    /// Whether `pin` is the PIN this credential was made from. Compares in constant time.
    public func matches(_ pin: String) -> Bool {
        Self.constantTimeEquals(Self.digest(for: pin, salt: salt), digest)
    }

    /// `SHA256(salt + UTF-8 pin)`.
    public static func digest(for pin: String, salt: Data) -> Data {
        var input = salt
        input.append(contentsOf: Array(pin.utf8))
        return Data(SHA256.hash(data: input))
    }

    /// `count` cryptographically secure random bytes.
    public static func makeSalt(count: Int = 16) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<max(0, count)).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }

    static func constantTimeEquals(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for (left, right) in zip(lhs, rhs) {
            difference |= left ^ right
        }
        return difference == 0
    }
}
