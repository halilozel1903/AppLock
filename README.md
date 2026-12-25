<p align="center">
  <img src="docs/banner.svg" alt="AppLock: Face ID, Touch ID and PIN lock screen for SwiftUI" width="100%">
</p>

<p align="center">
  <a href="https://github.com/halilozel1903/AppLock/actions/workflows/ci.yml"><img src="https://github.com/halilozel1903/AppLock/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/Swift-6.2%2B-F05138?logo=swift&logoColor=white" alt="Swift 6.2 or newer">
  <img src="https://img.shields.io/badge/iOS-17%2B%20%C2%B7%20Liquid%20Glass%20on%2026-000000?logo=apple" alt="iOS 17+">
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/SPM-compatible-brightgreen" alt="Swift Package Manager">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT License"></a>
</p>

**AppLock** puts a Face ID / Touch ID lock screen in front of your SwiftUI app. It locks when the app goes to the background (after a grace period you choose), unlocks with biometrics or the device passcode, offers an optional in-app **PIN pad** with retry limits, and hides your content in the app switcher. The lock screen uses **Liquid Glass** on iOS 26+.

One observable controller, one modifier:

```swift
@State private var appLock = AppLockController()

ContentView()
    .appLock(appLock)
```

## Screenshots

Captured from the example app (a small notes vault) on an iOS 27 simulator by CI.

| | Lock screen | PIN pad |
| :---: | :---: | :---: |
| **Light** | <img src="docs/screenshots/locked-light.png" alt="Lock screen with the app icon, title and an Unlock with Face ID button" width="260"> | <img src="docs/screenshots/pin-light.png" alt="PIN pad with two of four digits entered" width="260"> |
| **Dark** | <img src="docs/screenshots/locked-dark.png" alt="Lock screen in dark mode" width="260"> | <img src="docs/screenshots/pin-dark.png" alt="PIN pad in dark mode" width="260"> |

## Features

- 🔐 **One modifier**: `.appLock(controller)` on the root view covers the whole app. On iOS the lock screen lives in its own window, so open sheets, full-screen covers and alerts are hidden too.
- 🙂 **Face ID, Touch ID and Optic ID** through LocalAuthentication, falling back to the device passcode. Or biometrics only, with your in-app PIN as the fallback.
- ⏱ **Grace period**: lock immediately, or only after the app spent 30 seconds, 5 minutes or any other time in the background.
- 🔢 **In-app PIN pad** (4 to 6 digits). The PIN is stored as a salted SHA-256 hash in the Keychain, never in plain text. Simple PINs like `1111` or `1234` are rejected.
- 🚫 **Retry limits**: five wrong PINs lock the pad for 30 seconds, then 1, 5, 15 and 60 minutes. The counter survives relaunches.
- 🙈 **App switcher privacy**: the content is blurred (or covered) whenever the app is inactive.
- 🧊 **Liquid Glass** keys and buttons on iOS 26+ / macOS 26+, materials on iOS 17 to 18.
- 🧠 **Pure, tested logic**: the lock policy state machine, PIN validation and hashing and the lockout backoff are value types with an injectable clock, covered by Swift Testing.
- 🧪 **Injectable everything**: `Authenticator` for Face ID, `SecretStore` for the Keychain, a closure for the clock.
- 🧵 **Swift 6 strict concurrency**, `@Observable`, zero dependencies.

## Installation

Add the package in Xcode via **File › Add Package Dependencies…**:

```
https://github.com/halilozel1903/AppLock
```

or in `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/halilozel1903/AppLock", from: "1.1.0")
]
```

Add `NSFaceIDUsageDescription` to your Info.plist, for example *"Face ID keeps your notes private."* Without it, Face ID is not available to your app.

## Quick start

```swift
import AppLock
import SwiftUI

@main
struct NotesApp: App {
    @State private var appLock = AppLockController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .appLock(appLock)
        }
    }
}
```

That's it. The app locks on launch and every time it goes to the background. The lock screen shows the Face ID prompt as soon as it appears; the *Unlock with Face ID* button tries again after a cancel.

## Usage

### Policy

```swift
@State private var appLock = AppLockController(
    policy: AppLockPolicy(
        gracePeriod: 60,                  // stay unlocked for a minute in the background
        privacyProtection: .cover,        // opaque cover in the app switcher
        biometricReason: "Unlock to read your notes."
    )
)
```

| Option | Default | Meaning |
| --- | --- | --- |
| `gracePeriod` | `0` | Seconds the app may spend in the background before it locks |
| `locksOnLaunch` | `true` | Lock on a cold launch |
| `privacyProtection` | `.blur` | `.blur`, `.cover` or `.none` for the app switcher |
| `promptsBiometricsAutomatically` | `true` | Show the Face ID prompt as soon as the lock screen is active |
| `lockout` | 5 tries, then 30 s … 1 h | `LockoutPolicy(freeAttempts:durations:)` for wrong PINs |
| `pinRules` | 4 to 6 digits, no simple PINs | `PINRules(allowedLengths:rejectsSimplePINs:)` |
| `biometricReason` | "Unlock to access your data." | The text in the system prompt |

`policy` is a `var`, so a settings screen can bind to it: `$appLock.policy.gracePeriod`.

### In-app PIN

```swift
do {
    try appLock.setPIN("2580")     // throws PINError.tooSimple, .nonDigit or .invalidLength
} catch {
    message = error.localizedDescription
}

try appLock.removePIN()
```

With a PIN set, the lock screen shows an *Enter PIN* button under the Face ID button, and the PIN pad shows a Face ID key. Devices without biometrics or a passcode go straight to the PIN pad. To make the PIN the *only* fallback, use biometrics without the device passcode:

```swift
AppLockController(authenticator: LocalAuthenticator(mode: .biometricsOnly, fallbackTitle: "Enter PIN"))
```

Tapping *Enter PIN* in the system prompt then opens the in-app PIN pad.

### How locking is decided

`LockStateMachine` is a pure value type. `AppLockController` feeds it the scene phase with the time from its clock:

| Scene phase | Event | Effect |
| --- | --- | --- |
| launch | `.launched` | Locks when `locksOnLaunch` |
| `.inactive` | `.willResignActive` | Blurs or covers the content |
| `.background` | `.didEnterBackground(now)` | Remembers the time; locks right away when `gracePeriod == 0` |
| `.active` | `.didBecomeActive(now)` | Locks when `now - backgroundedAt >= gracePeriod` (or the clock went backwards), shows the content |

The Face ID prompt itself makes the scene `.inactive` without a trip to the background, so dismissing it never re-locks the app and never re-triggers the prompt. If there is no way to unlock (no PIN, no biometrics, no device passcode), the app does not lock at all.

### Controlling it yourself

```swift
appLock.lock()                          // for example from a "Lock Now" button
appLock.setEnabled(false)               // a "Require Face ID" toggle
await appLock.unlockWithBiometrics()    // your own unlock button
appLock.unlock(withPIN: pin)            // your own PIN field
```

`AppLockController` is `@Observable`, so `isLocked`, `isContentHidden`, `capability`, `pinLength`, `lockout` and friends can drive your own UI. The modifier also puts it into the environment: `@Environment(AppLockController.self)`.

### Custom icon and title

```swift
ContentView()
    .appLock(appLock, title: "Notes Vault") {
        Image("LockLogo")
            .resizable()
            .frame(width: 80, height: 80)
            .clipShape(.rect(cornerRadius: 18))
    }
```

Without an icon, the lock screen shows your app icon (or a lock symbol if it cannot be loaded). The title defaults to the app's display name. `LockScreenView` is public, too, for previews or your own presentation.

### Testing

Every dependency can be injected:

```swift
struct AlwaysFaceID: Authenticator {
    func capability() -> AuthenticationCapability { .init(biometry: .faceID, canAuthenticate: true) }
    func authenticate(reason: String) async -> AuthenticationResult { .success }
}

let controller = AppLockController(
    authenticator: AlwaysFaceID(),
    store: InMemorySecretStore(),
    now: { fixedDate }
)
```

`LockStateMachine`, `LockoutPolicy`, `LockoutState`, `PIN` and `PINCredential` have no side effects and can be tested on their own.

## Security notes

- The PIN is hashed with a random 16-byte salt and SHA-256 and kept in the Keychain with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`: not synced, not in backups restored to another device. A 4 to 6 digit PIN has at most a million values, so the hash alone does not stop an attacker who already has the Keychain item; the Keychain and the lockout are the real protection.
- The lockout uses the wall clock, like the grace period. A clock set backwards locks the app; a clock set forwards can shorten a PIN lockout.
- App Lock protects the UI. Encrypt data at rest with Data Protection (`NSFileProtectionComplete`) if it must stay private while the device is unlocked but the app is locked.

## How it looks on each OS

| | iOS 26+ / macOS 26+ | iOS 17 – 18 / macOS 14 – 15 |
| --- | --- | --- |
| Keys and Face ID circle | Interactive `glassEffect` | `.ultraThinMaterial` / `.thinMaterial` |
| Buttons | `.glassProminent` and `.glass` | `.borderedProminent` and `.bordered` |
| Presentation (iOS) | Separate window above alerts | Separate window above alerts |
| Presentation (macOS) | Overlay on the root view | Overlay on the root view |

## Example app

The `Example` folder contains *Notes Vault*, a small demo with a settings screen for the grace period, the app switcher privacy and the PIN. It uses [XcodeGen](https://github.com/yonaskolb/XcodeGen) so no project file has to live in the repo:

```bash
brew install xcodegen
cd Example && xcodegen generate
open AppLockDemo.xcodeproj
```

In the simulator, enable **Features › Face ID › Enrolled**, then use **Matching Face** or **Non-matching Face** when the prompt appears. Or set a PIN in the demo's settings.

## Requirements

- Xcode 26 or later (Swift 6.2 or newer); built and tested with Xcode 27 and Swift 6.4
- iOS 17+ / macOS 14+ (Liquid Glass automatically on 26+)

## Contributing

Issues and pull requests are welcome. Please run `swift test` before opening a PR.

## License

AppLock is available under the MIT license. See [LICENSE](LICENSE).
