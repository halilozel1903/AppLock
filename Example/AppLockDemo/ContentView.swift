import AppLock
import SwiftUI

struct Note: Identifiable, Hashable {
    let id: Int
    let title: String
    let preview: String
    let symbol: String
    let daysAgo: Int

    static let samples: [Note] = [
        Note(id: 1, title: "Trip to Lisbon", preview: "Flight TP 1357 leaves at 07:40. Hotel check-in after 3 PM, breakfast included.", symbol: "airplane", daysAgo: 0),
        Note(id: 2, title: "Cabin Wi-Fi", preview: "Network \"Pinewood\". The password is on the fridge magnet, not here.", symbol: "wifi", daysAgo: 1),
        Note(id: 3, title: "Gift ideas", preview: "Mom: a ceramics class. Deniz: the new Murakami. Alex: climbing shoes, size 42.", symbol: "gift", daysAgo: 3),
        Note(id: 4, title: "Journal, September", preview: "Finally finished the side project. Shipping it tomorrow morning.", symbol: "book.closed", daysAgo: 6),
        Note(id: 5, title: "Doctor's notes", preview: "Next check-up in March. Keep taking vitamin D in winter.", symbol: "cross.case", daysAgo: 12),
        Note(id: 6, title: "Apartment hunting", preview: "Viewing on Saturday at 11. Ask about the heating and the deposit.", symbol: "house", daysAgo: 20),
    ]
}

struct ContentView: View {
    @Environment(AppLockController.self) private var appLock
    @State private var showsSettings = false

    var body: some View {
        NavigationStack {
            List(Note.samples) { note in
                NavigationLink(value: note) {
                    NoteRow(note: note)
                }
            }
            .navigationTitle("Notes Vault")
            .navigationDestination(for: Note.self) { note in
                NoteDetailView(note: note)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") {
                        showsSettings = true
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Lock Now", systemImage: "lock.fill") {
                        appLock.lock()
                    }
                    .disabled(!appLock.isEnabled || !appLock.canLock)
                }
            }
            .sheet(isPresented: $showsSettings) {
                SettingsView()
            }
        }
    }
}

struct NoteRow: View {
    let note: Note

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: note.symbol)
                .font(.title3)
                .foregroundStyle(.orange)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(note.title)
                    .font(.headline)
                Text(note.preview)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
    }
}

struct NoteDetailView: View {
    let note: Note

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label(note.daysAgo == 0 ? "Today" : "\(note.daysAgo) days ago", systemImage: "calendar")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(note.preview)
                    .font(.body)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle(note.title)
    }
}

#Preview {
    ContentView()
        .environment(AppLockController(
            policy: AppLockPolicy(locksOnLaunch: false),
            authenticator: DemoAuthenticator(),
            store: InMemorySecretStore()
        ))
}
