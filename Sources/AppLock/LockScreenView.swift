import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The lock screen: app icon, title, a Face ID / Touch ID button and the PIN pad.
///
/// ``SwiftUICore/View/appLock(_:title:)`` shows it for you. It is public so you
/// can embed it in your own presentation or preview it.
public struct LockScreenView<Icon: View>: View {
    private let controller: AppLockController
    private let title: String
    private let icon: Icon

    /// - Parameters:
    ///   - controller: The controller that decides when to unlock.
    ///   - title: The title. Defaults to the app's display name.
    ///   - icon: The icon above the title.
    public init(controller: AppLockController, title: String? = nil, @ViewBuilder icon: () -> Icon) {
        self.controller = controller
        self.title = title ?? AppInfo.displayName
        self.icon = icon()
    }

    private var biometry: BiometryType { controller.capability.biometry }
    private var showsPINPad: Bool { controller.isShowingPINPad && controller.hasPIN }

    public var body: some View {
        ZStack {
            LockBackdrop()

            VStack(spacing: 0) {
                Spacer(minLength: 24)
                header
                Spacer(minLength: 28)
                if showsPINPad {
                    pinSection
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else {
                    biometricSection
                        .transition(.opacity)
                }
                Spacer(minLength: 20)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: 440)
        }
        .animation(.snappy, value: showsPINPad)
        .sensoryFeedback(.error, trigger: controller.wrongPINCount)
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 16) {
            icon
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(title)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                }
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var subtitle: String {
        if showsPINPad {
            return "Enter your PIN to unlock."
        }
        if controller.capability.canAuthenticate {
            return biometry == .none ? "Use your device passcode to unlock." : "Use \(biometry.displayName) to unlock."
        }
        return "Enter your PIN to unlock."
    }

    // MARK: - Biometrics

    private var biometricSection: some View {
        VStack(spacing: 28) {
            Button {
                Task { await controller.unlockWithBiometrics() }
            } label: {
                Image(systemName: biometry.symbolName)
                    .font(.system(size: 52, weight: .light))
                    .foregroundStyle(.tint)
                    .frame(width: 112, height: 112)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .appLockGlass(in: Circle())
            .disabled(!controller.capability.canAuthenticate || controller.isAuthenticating)
            .accessibilityLabel(unlockTitle)

            VStack(spacing: 12) {
                Button {
                    Task { await controller.unlockWithBiometrics() }
                } label: {
                    Label(unlockTitle, systemImage: biometry.symbolName)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonBorderShape(.capsule)
                .appLockPrimaryButtonStyle()
                .disabled(!controller.capability.canAuthenticate || controller.isAuthenticating)

                if controller.hasPIN {
                    Button {
                        controller.showPINPad()
                    } label: {
                        Label("Enter PIN", systemImage: "circle.grid.3x3.fill")
                            .font(.body.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonBorderShape(.capsule)
                    .appLockSecondaryButtonStyle()
                }
            }
            .frame(maxWidth: 320)
        }
    }

    private var unlockTitle: String {
        biometry == .none ? "Unlock with Passcode" : "Unlock with \(biometry.displayName)"
    }

    // MARK: - PIN

    @ViewBuilder
    private var pinSection: some View {
        if controller.lockout.lockedUntil != nil {
            // Re-render every second so the countdown moves and the pad re-enables itself.
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                pinContent
            }
        } else {
            pinContent
        }
    }

    private var pinContent: some View {
        let isLockedOut = controller.isLockedOut
        return VStack(spacing: 20) {
            PINDots(length: controller.pinLength ?? 4, filled: controller.enteredDigitCount)
                .phaseAnimator([0, -14, 14, -10, 10, -4] as [CGFloat], trigger: controller.wrongPINCount) { content, offset in
                    content.offset(x: offset)
                } animation: { _ in
                    .linear(duration: 0.05)
                }

            statusLine(isLockedOut: isLockedOut)
                .frame(height: 20)

            PINPad(
                biometry: controller.capability.canAuthenticate ? biometry : nil,
                isEnabled: !isLockedOut,
                canDelete: controller.enteredDigitCount > 0,
                onDigit: { controller.enterDigit($0) },
                onDelete: { controller.deleteDigit() },
                onBiometry: { Task { await controller.unlockWithBiometrics() } }
            )
        }
        .sensoryFeedback(.selection, trigger: controller.enteredDigitCount)
    }

    @ViewBuilder
    private func statusLine(isLockedOut: Bool) -> some View {
        if isLockedOut {
            Text("Too many attempts. Try again in \(Self.format(controller.lockoutRemaining)).")
                .font(.footnote.weight(.medium).monospacedDigit())
                .foregroundStyle(.red)
        } else if controller.wrongPINCount > 0, controller.lockout.failedAttempts > 0 {
            Text(wrongPINText)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.red)
        } else {
            Color.clear
        }
    }

    private var wrongPINText: String {
        guard let left = controller.remainingAttempts, left > 0 else { return "Wrong PIN." }
        return left == 1 ? "Wrong PIN. 1 attempt left." : "Wrong PIN. \(left) attempts left."
    }

    static func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

public extension LockScreenView where Icon == AppLockIcon {
    /// A lock screen with the app's own icon.
    init(controller: AppLockController, title: String? = nil) {
        self.init(controller: controller, title: title) { AppLockIcon() }
    }
}

// MARK: - PIN pad

struct PINDots: View {
    let length: Int
    let filled: Int

    var body: some View {
        HStack(spacing: 18) {
            ForEach(0..<length, id: \.self) { index in
                Circle()
                    .fill(index < filled ? Color.primary : Color.clear)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.55), lineWidth: 1.5))
                    .frame(width: 14, height: 14)
            }
        }
        .animation(.snappy(duration: 0.15), value: filled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(filled) of \(length) digits entered")
    }
}

struct PINPad: View {
    /// The biometry key in the bottom-left corner, or `nil` to leave it empty.
    let biometry: BiometryType?
    let isEnabled: Bool
    let canDelete: Bool
    let onDigit: (Int) -> Void
    let onDelete: () -> Void
    let onBiometry: () -> Void

    private let keySize: CGFloat = 78
    private let rows: [[Int]] = [[1, 2, 3], [4, 5, 6], [7, 8, 9]]
    private static let letters = ["", "", "ABC", "DEF", "GHI", "JKL", "MNO", "PQRS", "TUV", "WXYZ"]

    var body: some View {
        Grid(horizontalSpacing: 24, verticalSpacing: 16) {
            ForEach(rows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { digit in
                        digitKey(digit)
                    }
                }
            }
            GridRow {
                if let biometry, biometry != .none {
                    Button(action: onBiometry) {
                        Image(systemName: biometry.symbolName)
                            .font(.system(size: 30, weight: .regular))
                            .foregroundStyle(.tint)
                            .frame(width: keySize, height: keySize)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Unlock with \(biometry.displayName)")
                } else {
                    Color.clear.frame(width: keySize, height: keySize)
                }

                digitKey(0)

                Button(action: onDelete) {
                    Image(systemName: "delete.left")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(.primary)
                        .frame(width: keySize, height: keySize)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .opacity(canDelete ? 1 : 0)
                .disabled(!canDelete)
                .accessibilityLabel("Delete")
            }
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
        .animation(.easeInOut(duration: 0.2), value: isEnabled)
    }

    private func digitKey(_ digit: Int) -> some View {
        Button {
            onDigit(digit)
        } label: {
            VStack(spacing: 0) {
                Text(verbatim: String(digit))
                    .font(.system(size: 34, weight: .regular, design: .rounded))
                if !Self.letters[digit].isEmpty {
                    Text(verbatim: Self.letters[digit])
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.5)
                        .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
            .frame(width: keySize, height: keySize)
            .contentShape(Circle())
        }
        .buttonStyle(PINKeyButtonStyle())
        .accessibilityLabel(String(digit))
    }
}

struct PINKeyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .appLockKeyBackground(isPressed: configuration.isPressed)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Backdrop, privacy cover, icon

/// The opaque, softly tinted background of the lock screen.
struct LockBackdrop: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.background)
            LinearGradient(
                colors: [Color.accentColor.opacity(0.28), Color.accentColor.opacity(0.04)],
                startPoint: .top,
                endPoint: .bottom
            )
            Circle()
                .fill(Color.accentColor.opacity(0.30))
                .frame(width: 340, height: 340)
                .blur(radius: 90)
                .offset(x: -130, y: -280)
            Circle()
                .fill(Color.purple.opacity(0.22))
                .frame(width: 300, height: 300)
                .blur(radius: 90)
                .offset(x: 150, y: 300)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// What the app switcher shows while the app is unlocked but inactive.
struct PrivacyCoverView<Icon: View>: View {
    let protection: PrivacyProtection
    let icon: Icon

    var body: some View {
        ZStack {
            if protection == .cover {
                LockBackdrop()
            } else {
                Rectangle()
                    .fill(.ultraThickMaterial)
                    .ignoresSafeArea()
            }
            icon
        }
        .accessibilityHidden(true)
    }
}

/// The app's own icon when it can be found, otherwise a lock on a gradient.
public struct AppLockIcon: View {
    private let size: CGFloat

    public init(size: CGFloat = 76) {
        self.size = size
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        Group {
            if let icon = Self.appIcon {
                icon
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.24, green: 0.56, blue: 1.0), Color(red: 0.43, green: 0.30, blue: 0.96)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "lock.fill")
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
        }
    }

    @MainActor
    private static var appIcon: Image? {
        #if canImport(UIKit)
        guard let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any],
              let primary = icons["CFBundlePrimaryIcon"] as? [String: Any]
        else { return nil }
        let name = (primary["CFBundleIconFiles"] as? [String])?.last ?? (primary["CFBundleIconName"] as? String)
        guard let name, let image = UIImage(named: name) else { return nil }
        return Image(uiImage: image)
        #elseif canImport(AppKit)
        guard let image = NSApplication.shared.applicationIconImage else { return nil }
        return Image(nsImage: image)
        #else
        return nil
        #endif
    }
}

enum AppInfo {
    static var displayName: String {
        let bundle = Bundle.main
        return bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "App"
    }
}

// MARK: - Glass styling

extension View {
    @ViewBuilder
    func appLockPrimaryButtonStyle() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    func appLockSecondaryButtonStyle() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }

    /// Interactive Liquid Glass on iOS 26 / macOS 26, a thin material before.
    @ViewBuilder
    func appLockGlass(in shape: some Shape) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background(.thinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.22), lineWidth: 0.5))
        }
    }

    @ViewBuilder
    func appLockKeyBackground(isPressed: Bool) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            glassEffect(.regular.interactive(), in: Circle())
        } else {
            background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().fill(Color.primary.opacity(isPressed ? 0.14 : 0)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
        }
    }
}

#Preview("Face ID") {
    LockScreenView(controller: .preview(showingPINPad: false), title: "Notes Vault")
}

#Preview("PIN") {
    LockScreenView(controller: .preview(showingPINPad: true), title: "Notes Vault")
}

private struct PreviewAuthenticator: Authenticator {
    func capability() -> AuthenticationCapability {
        AuthenticationCapability(biometry: .faceID, canAuthenticate: true)
    }

    func authenticate(reason: String) async -> AuthenticationResult {
        .cancelled
    }
}

extension AppLockController {
    /// A locked controller for previews, with the PIN `2580`.
    static func preview(showingPINPad: Bool) -> AppLockController {
        let controller = AppLockController(
            policy: AppLockPolicy(promptsBiometricsAutomatically: false),
            authenticator: PreviewAuthenticator(),
            store: InMemorySecretStore()
        )
        try? controller.setPIN("2580")
        controller.lock()
        if showingPINPad {
            controller.showPINPad()
            controller.enterDigit(2)
            controller.enterDigit(5)
        }
        return controller
    }
}
