import SwiftUI
#if os(iOS)
import UIKit
#endif

public extension View {
    /// Covers the app with a lock screen while `controller` is locked, hides the
    /// content in the app switcher, and feeds scene phase changes into the
    /// controller. Also puts the controller into the environment.
    ///
    /// Attach it to the root view of your `WindowGroup`:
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
    ///
    /// On iOS the lock screen lives in its own window above everything else,
    /// so sheets, full-screen covers and alerts stay hidden too.
    ///
    /// - Parameters:
    ///   - controller: Decides when to lock and unlocks.
    ///   - title: The lock screen title. Defaults to the app's display name.
    func appLock(_ controller: AppLockController, title: String? = nil) -> some View {
        modifier(AppLockModifier(controller: controller, title: title, icon: { AppLockIcon() }))
    }

    /// Like ``appLock(_:title:)``, with your own icon on the lock screen.
    ///
    /// ```swift
    /// ContentView()
    ///     .appLock(appLock, title: "Notes Vault") {
    ///         Image("Logo").resizable().frame(width: 76, height: 76)
    ///     }
    /// ```
    func appLock<Icon: View>(
        _ controller: AppLockController,
        title: String? = nil,
        @ViewBuilder icon: @escaping () -> Icon
    ) -> some View {
        modifier(AppLockModifier(controller: controller, title: title, icon: icon))
    }
}

struct AppLockModifier<Icon: View>: ViewModifier {
    let controller: AppLockController
    let title: String?
    let icon: () -> Icon

    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let isLocked = controller.isLocked
        let isHidden = controller.isContentHidden
        let protection = controller.policy.privacyProtection

        return content
            .blur(radius: isHidden && protection == .blur ? 24 : 0)
            .accessibilityHidden(isLocked || isHidden)
            .overlay {
                #if os(iOS)
                // The lock screen itself is in a separate window. This opaque layer
                // makes sure no frame of the content shows before that window is up.
                if isLocked || (isHidden && protection == .cover) {
                    LockBackdrop()
                }
                #else
                AppLockOverlay(controller: controller, title: title, icon: icon)
                #endif
            }
            #if os(iOS)
            .background {
                LockWindowPresenter(isPresented: isLocked || isHidden) {
                    AppLockOverlay(controller: controller, title: title, icon: icon)
                }
            }
            #endif
            .onChange(of: scenePhase, initial: true) { _, phase in
                controller.scenePhaseChanged(to: phase)
            }
            .environment(controller)
    }
}

/// The lock screen or the privacy cover, whichever applies.
struct AppLockOverlay<Icon: View>: View {
    let controller: AppLockController
    let title: String?
    let icon: () -> Icon

    var body: some View {
        ZStack {
            if controller.isLocked {
                LockScreenView(controller: controller, title: title, icon: icon)
                    .transition(.opacity)
            } else if controller.isContentHidden {
                PrivacyCoverView(protection: controller.policy.privacyProtection, icon: icon())
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: controller.isLocked)
        .animation(.easeInOut(duration: 0.2), value: controller.isContentHidden)
    }
}

#if os(iOS)
/// Shows the lock screen in a window above the app's own windows.
struct LockWindowPresenter<Overlay: View>: UIViewRepresentable {
    let isPresented: Bool
    let overlay: () -> Overlay

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SceneReaderView {
        let view = SceneReaderView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        let coordinator = context.coordinator
        view.onSceneChange = { [weak coordinator] scene in
            coordinator?.sceneDidChange(scene)
        }
        return view
    }

    func updateUIView(_ view: SceneReaderView, context: Context) {
        let coordinator = context.coordinator
        if coordinator.makeContent == nil {
            let overlay = overlay
            coordinator.makeContent = { AnyView(overlay()) }
        }
        if let scene = view.window?.windowScene {
            coordinator.scene = scene
        }
        coordinator.setPresented(isPresented)
    }

    static func dismantleUIView(_ view: SceneReaderView, coordinator: Coordinator) {
        coordinator.tearDown()
    }

    @MainActor
    final class Coordinator {
        var scene: UIWindowScene?
        var makeContent: (() -> AnyView)?
        private var isPresented = false
        private var window: UIWindow?

        func sceneDidChange(_ scene: UIWindowScene?) {
            guard let scene else { return }
            self.scene = scene
            setPresented(isPresented)
        }

        func setPresented(_ presented: Bool) {
            isPresented = presented
            if presented {
                show()
            } else {
                hide()
            }
        }

        func tearDown() {
            window?.isHidden = true
            window = nil
        }

        private func show() {
            guard let scene else { return }
            if window == nil || window?.windowScene !== scene {
                window?.isHidden = true
                let newWindow = UIWindow(windowScene: scene)
                newWindow.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
                newWindow.backgroundColor = .clear
                let host = UIHostingController(rootView: makeContent?() ?? AnyView(EmptyView()))
                host.view.backgroundColor = .clear
                newWindow.rootViewController = host
                window = newWindow
            }
            guard let window else { return }
            window.layer.removeAllAnimations()
            window.alpha = 1
            if window.isHidden || !window.isKeyWindow {
                window.makeKeyAndVisible()
            }
        }

        private func hide() {
            guard let window, !window.isHidden else { return }
            UIView.animate(withDuration: 0.25) {
                window.alpha = 0
            } completion: { [weak self] _ in
                guard let self, !self.isPresented else { return }
                window.isHidden = true
                window.alpha = 1
                // Give the keyboard focus back to the app's own window.
                self.scene?.windows.first { $0 !== window && !$0.isHidden }?.makeKey()
            }
        }
    }
}

/// Reports the window scene it is placed in.
final class SceneReaderView: UIView {
    var onSceneChange: (@MainActor (UIWindowScene?) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onSceneChange?(window?.windowScene)
    }
}
#endif
