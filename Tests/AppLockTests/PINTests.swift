import Foundation
import Testing
@testable import AppLock

@Suite("PIN validation")
struct PINValidationTests {
    @Test(arguments: ["2580", "13579", "904172"])
    func acceptsGoodPINs(pin: String) throws {
        try PIN.validate(pin)
    }

    @Test(arguments: ["12a4", "25 80", "２５８０", "٢٥٨٠", "-258"])
    func rejectsNonDigits(pin: String) {
        #expect(throws: PINError.nonDigit) { try PIN.validate(pin) }
    }

    @Test(arguments: ["", "258", "2580147"])
    func rejectsWrongLengths(pin: String) {
        #expect(throws: PINError.invalidLength(allowed: 4...6)) { try PIN.validate(pin) }
    }

    @Test(arguments: ["0000", "1234", "6543", "012345", "999999"])
    func rejectsSimplePINs(pin: String) {
        #expect(throws: PINError.tooSimple) { try PIN.validate(pin) }
    }

    @Test func simplePINsCanBeAllowed() throws {
        try PIN.validate("1234", rules: PINRules(rejectsSimplePINs: false))
    }

    @Test func customLengthsAreClampedToFourToSix() throws {
        let rules = PINRules(allowedLengths: 2...9)
        #expect(rules.allowedLengths == 4...6)
        let sixOnly = PINRules(allowedLengths: 6...6)
        #expect(throws: PINError.invalidLength(allowed: 6...6)) { try PIN.validate("2580", rules: sixOnly) }
        try PIN.validate("258014", rules: sixOnly)
    }

    @Test func simpleDetection() {
        #expect(PIN.isSimple("1111"))
        #expect(PIN.isSimple("3456"))
        #expect(PIN.isSimple("9876"))
        #expect(!PIN.isSimple("1212"))
        #expect(!PIN.isSimple("1235"))
        #expect(!PIN.isSimple("9012"), "Wrapping around is not a straight run")
    }

    @Test func errorsHaveMessages() {
        #expect(PINError.invalidLength(allowed: 4...6).localizedDescription == "A PIN must have 4 to 6 digits.")
        #expect(PINError.invalidLength(allowed: 6...6).localizedDescription == "A PIN must have 6 digits.")
    }
}

@Suite("PIN hashing")
struct PINHashingTests {
    @Test func digestIsSHA256OfSaltAndPIN() {
        // SHA-256("1234")
        #expect(PINCredential.digest(for: "1234", salt: Data()).hex
            == "03ac674216f3e15c761ee1a5e255f067953623c8b388b4459e13f978d7c846f4")
        // SHA-256("12" + "34") must equal the same digest: salt bytes come first.
        #expect(PINCredential.digest(for: "34", salt: Data("12".utf8))
            == PINCredential.digest(for: "1234", salt: Data()))
    }

    @Test func credentialMatchesOnlyItsPIN() {
        let credential = PINCredential(pin: "2580")
        #expect(credential.matches("2580"))
        #expect(!credential.matches("2581"))
        #expect(!credential.matches("25800"))
        #expect(!credential.matches(""))
        #expect(credential.length == 4)
    }

    @Test func credentialDoesNotContainThePIN() throws {
        let credential = PINCredential(pin: "2580", salt: Data(repeating: 7, count: 16))
        let json = try String(decoding: JSONEncoder().encode(credential), as: UTF8.self)
        #expect(!json.contains("2580"))
        #expect(credential.digest.count == 32)
    }

    @Test func saltMakesEqualPINsHashDifferently() {
        let first = PINCredential(pin: "2580")
        let second = PINCredential(pin: "2580")
        #expect(first.salt.count == 16)
        #expect(first.salt != second.salt)
        #expect(first.digest != second.digest)
        #expect(second.matches("2580"))
    }

    @Test func sameSaltIsDeterministic() {
        let salt = Data([1, 2, 3, 4])
        #expect(PINCredential(pin: "2580", salt: salt) == PINCredential(pin: "2580", salt: salt))
    }

    @Test func constantTimeComparison() {
        #expect(PINCredential.constantTimeEquals(Data([1, 2, 3]), Data([1, 2, 3])))
        #expect(!PINCredential.constantTimeEquals(Data([1, 2, 3]), Data([1, 2, 4])))
        #expect(!PINCredential.constantTimeEquals(Data([1, 2, 3]), Data([1, 2])))
    }
}

@Suite("PIN vault")
struct PINVaultTests {
    @Test func savesLoadsAndRemovesTheCredential() throws {
        let store = InMemorySecretStore()
        let vault = PINVault(store: store)
        #expect(vault.credential() == nil)

        let credential = PINCredential(pin: "2580")
        try vault.saveCredential(credential)
        #expect(vault.credential() == credential)
        #expect(store.keys == [PINVault.credentialKey])

        try vault.removeCredential()
        #expect(vault.credential() == nil)
        try vault.removeCredential()
    }

    @Test func corruptDataReadsAsNothing() throws {
        let store = InMemorySecretStore([PINVault.credentialKey: Data("nope".utf8), PINVault.lockoutKey: Data()])
        let vault = PINVault(store: store)
        #expect(vault.credential() == nil)
        #expect(vault.lockoutState() == LockoutState())
    }

    @Test func persistsTheLockout() throws {
        let vault = PINVault(store: InMemorySecretStore())
        let state = LockoutState(failedAttempts: 5, lockedUntil: Date(timeIntervalSince1970: 1_800_000_030))
        try vault.saveLockout(state)
        #expect(vault.lockoutState() == state)
    }
}
