import AppLock
import SwiftUI

@main
struct AppLockDemoApp: App {
    @State private var appLock: AppLockController

    init() {
        if let scene = ScreenshotScene.current {
            // Fake Face ID and an in-memory PIN: no system prompt, nothing written to the Keychain.
            _appLock = State(initialValue: scene.makeController())
        } else {
            _appLock = State(initialValue: AppLockController(
                policy: AppLockPolicy(biometricReason: "Unlock to read your notes."),
                authenticator: LocalAuthenticator(),
                store: KeychainSecretStore()
            ))
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .appLock(appLock, title: "Notes Vault") {
                    VaultIcon()
                }
        }
    }
}
