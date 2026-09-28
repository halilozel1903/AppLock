import SwiftUI

/// The demo's app icon, shown in the lock screen's icon slot.
struct VaultIcon: View {
    var size: CGFloat = 80

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color(red: 1.0, green: 0.82, blue: 0.28), Color(red: 1.0, green: 0.56, blue: 0.12)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: "note.text")
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .shadow(color: .orange.opacity(0.35), radius: 14, y: 6)
            .accessibilityHidden(true)
    }
}
