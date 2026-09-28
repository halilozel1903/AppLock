import AppLock
import Foundation

/// Scenes used by CI to capture the README screenshots.
/// Launch with `-screenshot <scene>`; normal launches are unaffected.
enum ScreenshotScene: String {
    /// The lock screen with the Face ID button.
    case locked
    /// The PIN pad with two digits entered.
    case pin

    static var current: ScreenshotScene? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-screenshot"), arguments.indices.contains(index + 1) else {
            return nil
        }
        return ScreenshotScene(rawValue: arguments[index + 1])
    }

    /// A locked controller with a fake Face ID sensor and the PIN 2580.
    /// The automatic prompt is off, so no system Face ID alert can appear.
    @MainActor
    func makeController() -> AppLockController {
        let controller = AppLockController(
            policy: AppLockPolicy(promptsBiometricsAutomatically: false),
            authenticator: DemoAuthenticator(),
            store: InMemorySecretStore()
        )
        try? controller.setPIN("2580")
        controller.lock()
        if self == .pin {
            controller.showPINPad()
            controller.enterDigit(2)
            controller.enterDigit(5)
        }
        return controller
    }
}

/// Pretends to be a Face ID sensor that always recognizes the user.
/// Real apps use `LocalAuthenticator()`.
struct DemoAuthenticator: Authenticator {
    func capability() -> AuthenticationCapability {
        AuthenticationCapability(biometry: .faceID, canAuthenticate: true)
    }

    func authenticate(reason: String) async -> AuthenticationResult {
        try? await Task.sleep(for: .milliseconds(600))
        return .success
    }
}
