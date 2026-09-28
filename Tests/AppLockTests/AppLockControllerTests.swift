import Foundation
import SwiftUI
import Testing
@testable import AppLock

@MainActor
@Suite("AppLockController")
struct AppLockControllerTests {
    let clock = TestClock()
    let store = InMemorySecretStore()

    private func makeController(
        _ authenticator: FakeAuthenticator = FakeAuthenticator(),
        policy: AppLockPolicy = AppLockPolicy(promptsBiometricsAutomatically: false),
        pin: String? = nil
    ) throws -> AppLockController {
        if let pin {
            try PINVault(store: store).saveCredential(PINCredential(pin: pin))
        }
        let clock = clock
        return AppLockController(policy: policy, authenticator: authenticator, store: store, now: { clock.now })
    }

    private func enter(_ pin: String, on controller: AppLockController) {
        for character in pin {
            controller.enterDigit(Int(String(character))!)
        }
    }

    // MARK: Launch and lifecycle

    @Test func locksOnLaunch() throws {
        let controller = try makeController()
        #expect(controller.isLocked)
        #expect(!controller.isShowingPINPad)
    }

    @Test func doesNotLockWithoutAnyWayToUnlock() throws {
        let controller = try makeController(FakeAuthenticator(capability: .unavailable))
        #expect(!controller.canLock)
        #expect(!controller.isLocked)
        controller.lock()
        #expect(!controller.isLocked)
    }

    @Test func pinOnlyDeviceStartsOnThePINPad() throws {
        let controller = try makeController(FakeAuthenticator(capability: .unavailable), pin: "2580")
        #expect(controller.isLocked)
        #expect(controller.isShowingPINPad)
        #expect(controller.pinLength == 4)
    }

    @Test func gracePeriodUsesTheInjectedClock() async throws {
        let controller = try makeController(policy: AppLockPolicy(gracePeriod: 60, promptsBiometricsAutomatically: false))
        await controller.unlockWithBiometrics()
        #expect(!controller.isLocked)

        controller.scenePhaseChanged(to: .inactive)
        #expect(controller.isContentHidden)
        controller.scenePhaseChanged(to: .background)
        clock.advance(by: 30)
        controller.scenePhaseChanged(to: .inactive)
        controller.scenePhaseChanged(to: .active)
        #expect(!controller.isLocked)
        #expect(!controller.isContentHidden)

        controller.scenePhaseChanged(to: .background)
        clock.advance(by: 60)
        controller.scenePhaseChanged(to: .active)
        #expect(controller.isLocked)
    }

    @Test func disablingUnlocksAndStopsLocking() throws {
        let controller = try makeController()
        controller.setEnabled(false)
        #expect(!controller.isLocked)
        controller.scenePhaseChanged(to: .background)
        controller.scenePhaseChanged(to: .active)
        #expect(!controller.isLocked)
        controller.setEnabled(true)
        controller.lock()
        #expect(controller.isLocked)
    }

    @Test func automaticPromptIsArmedOnlyByLocking() throws {
        let controller = try makeController(policy: .default)
        #expect(controller.pendingAutomaticPrompt)
        controller.scenePhaseChanged(to: .active)
        #expect(!controller.pendingAutomaticPrompt, "Consumed by the first activation")
        // Coming back from the system prompt (inactive -> active) must not prompt again.
        controller.scenePhaseChanged(to: .inactive)
        controller.scenePhaseChanged(to: .active)
        #expect(!controller.pendingAutomaticPrompt)
    }

    // MARK: Biometrics

    @Test func biometricSuccessUnlocks() async throws {
        let authenticator = FakeAuthenticator(results: [.success])
        let controller = try makeController(authenticator)
        #expect(await controller.unlockWithBiometrics() == .success)
        #expect(!controller.isLocked)
        #expect(authenticator.promptCount == 1)
        #expect(await controller.unlockWithBiometrics() == nil, "No prompt while unlocked")
    }

    @Test func cancelKeepsTheAppLocked() async throws {
        let controller = try makeController(FakeAuthenticator(results: [.cancelled]), pin: "2580")
        #expect(await controller.unlockWithBiometrics() == .cancelled)
        #expect(controller.isLocked)
        #expect(!controller.isShowingPINPad)
        #expect(controller.lastAuthenticationResult == .cancelled)
    }

    @Test func fallbackOpensThePINPad() async throws {
        let controller = try makeController(FakeAuthenticator(results: [.fallback]), pin: "2580")
        await controller.unlockWithBiometrics()
        #expect(controller.isLocked)
        #expect(controller.isShowingPINPad)
    }

    @Test func systemBiometryLockoutFallsBackToPIN() async throws {
        let authenticator = FakeAuthenticator(results: [.lockedOut])
        let controller = try makeController(authenticator, pin: "2580")
        await controller.unlockWithBiometrics()
        #expect(controller.isShowingPINPad)
    }

    // MARK: PIN

    @Test func correctPINUnlocks() throws {
        let controller = try makeController(pin: "2580")
        controller.showPINPad()
        enter("258", on: controller)
        #expect(controller.enteredDigitCount == 3)
        #expect(controller.isLocked)
        controller.enterDigit(0)
        #expect(!controller.isLocked)
        #expect(controller.enteredDigitCount == 0)
        #expect(!controller.isShowingPINPad)
    }

    @Test func deleteRemovesTheLastDigit() throws {
        let controller = try makeController(pin: "2580")
        enter("25", on: controller)
        controller.deleteDigit()
        #expect(controller.enteredDigitCount == 1)
        enter("580", on: controller)
        #expect(!controller.isLocked)
    }

    @Test func invalidDigitsAreIgnored() throws {
        let controller = try makeController(pin: "2580")
        controller.enterDigit(10)
        controller.enterDigit(-1)
        #expect(controller.enteredDigitCount == 0)
    }

    @Test func wrongPINsLeadToALockout() throws {
        let controller = try makeController(pin: "2580")
        for attempt in 1...4 {
            enter("1470", on: controller)
            #expect(controller.wrongPINCount == attempt)
            #expect(controller.remainingAttempts == 5 - attempt)
        }
        #expect(!controller.isLockedOut)
        enter("1470", on: controller)
        #expect(controller.isLockedOut)
        #expect(controller.lockoutRemaining == 30)

        // The pad ignores input while locked out, even the right PIN.
        enter("2580", on: controller)
        #expect(controller.isLocked)
        #expect(controller.enteredDigitCount == 0)
        #expect(!controller.unlock(withPIN: "2580"))

        clock.advance(by: 30)
        #expect(!controller.isLockedOut)
        enter("2580", on: controller)
        #expect(!controller.isLocked)
        #expect(controller.lockout == LockoutState())
    }

    @Test func lockoutSurvivesARelaunch() throws {
        let first = try makeController(pin: "2580")
        for _ in 1...5 {
            first.unlock(withPIN: "1470")
        }
        let second = try makeController()
        #expect(second.isLockedOut)
        #expect(second.lockout.failedAttempts == 5)
    }

    @Test func setAndRemovePIN() throws {
        let controller = try makeController()
        #expect(throws: PINError.tooSimple) { try controller.setPIN("1234") }
        #expect(!controller.hasPIN)

        try controller.setPIN("904172")
        #expect(controller.pinLength == 6)
        #expect(PINVault(store: store).credential()?.matches("904172") == true)

        try controller.removePIN()
        #expect(!controller.hasPIN)
        #expect(PINVault(store: store).credential() == nil)
    }

    @Test func pinIsIgnoredWhileUnlocked() async throws {
        let controller = try makeController(pin: "2580")
        await controller.unlockWithBiometrics()
        #expect(!controller.unlock(withPIN: "1470"))
        #expect(controller.lockout.failedAttempts == 0)
    }
}
