import AppLock
import SwiftUI

struct SettingsView: View {
    @Environment(AppLockController.self) private var appLock
    @Environment(\.dismiss) private var dismiss

    @State private var isEnabled = true
    @State private var newPIN = ""
    @State private var pinMessage: String?

    private let gracePeriods: [TimeInterval] = [0, 30, 60, 300, 900]

    var body: some View {
        @Bindable var appLock = appLock

        NavigationStack {
            Form {
                Section {
                    Toggle("Lock Notes Vault", isOn: $isEnabled)
                    LabeledContent("Biometrics", value: biometricsDescription)
                } footer: {
                    Text("Without Face ID, Touch ID or a device passcode, set an in-app PIN so the vault can lock.")
                }

                Section("Require unlock") {
                    Picker("After leaving the app", selection: $appLock.policy.gracePeriod) {
                        ForEach(gracePeriods, id: \.self) { seconds in
                            Text(label(for: seconds)).tag(seconds)
                        }
                    }
                }

                Section {
                    Picker("App switcher", selection: $appLock.policy.privacyProtection) {
                        Text("Blur").tag(PrivacyProtection.blur)
                        Text("Cover").tag(PrivacyProtection.cover)
                        Text("Show content").tag(PrivacyProtection.none)
                    }
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("What the app switcher and Control Center show while the vault is open.")
                }

                Section {
                    if let length = appLock.pinLength {
                        LabeledContent("Current PIN", value: "\(length) digits")
                    }
                    SecureField(appLock.hasPIN ? "New PIN" : "PIN (4 to 6 digits)", text: $newPIN)
                        .keyboardType(.numberPad)
                    Button(appLock.hasPIN ? "Change PIN" : "Set PIN") {
                        savePIN()
                    }
                    .disabled(newPIN.isEmpty)
                    if appLock.hasPIN {
                        Button("Remove PIN", role: .destructive) {
                            try? appLock.removePIN()
                            pinMessage = nil
                        }
                    }
                } header: {
                    Text("In-app PIN")
                } footer: {
                    if let pinMessage {
                        Text(pinMessage)
                    } else {
                        Text("Stored as a salted SHA-256 hash in the Keychain. Five wrong tries lock the pad for 30 seconds, then longer.")
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { isEnabled = appLock.isEnabled }
            .onChange(of: isEnabled) { _, enabled in
                appLock.setEnabled(enabled)
            }
        }
    }

    private var biometricsDescription: String {
        let capability = appLock.capability
        if capability.canAuthenticate {
            return capability.biometry == .none ? "Device passcode" : capability.biometry.displayName
        }
        return capability.biometry == .none ? "Not available" : "\(capability.biometry.displayName) not set up"
    }

    private func label(for seconds: TimeInterval) -> String {
        switch seconds {
        case 0: "Immediately"
        case ..<60: "After \(Int(seconds)) seconds"
        case 60: "After 1 minute"
        default: "After \(Int(seconds / 60)) minutes"
        }
    }

    private func savePIN() {
        do {
            try appLock.setPIN(newPIN)
            newPIN = ""
            pinMessage = "PIN saved."
        } catch {
            pinMessage = error.localizedDescription
        }
    }
}
