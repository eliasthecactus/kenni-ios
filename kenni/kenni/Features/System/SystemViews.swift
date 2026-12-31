import SwiftUI
import SwiftData

/// The local database couldn't be opened. Keys live in the Keychain, so wiping
/// the store loses contacts and history but never the identity.
struct StoreErrorView: View {
    let details: String
    @State private var confirmReset = false
    @State private var didReset = false

    var body: some View {
        FillingScroll {
            VStack(alignment: .leading, spacing: 14) {
                KenniMark(size: 48).padding(.vertical, 24)
                Text(L("KENNI couldn't open its data")).kenniHeading(40)
                Text(didReset
                     ? L("Local data was cleared. Close KENNI completely and open it again.")
                     : L("Your identity is safe in the Keychain. Try restarting KENNI. If this keeps happening, clear the local data: contacts and history on this phone are removed, your identity stays."))
                    .kenniNote(19)
                Text(details)
                    .font(.kenniMono(13, bold: false))
                    .foregroundStyle(Color.kenniSecondary)
                    .lineLimit(3)
                Spacer(minLength: 20)
                if !didReset {
                    Button(L("Clear local data")) { confirmReset = true }
                        .buttonStyle(.kenniDanger)
                }
            }
        }
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
        .confirmationDialog(L("Remove contacts and history from this phone?"), isPresented: $confirmReset,
                            titleVisibility: .visible) {
            Button(L("Clear local data"), role: .destructive) {
                StoreFiles.removeDefaultStore()
                didReset = true
            }
        }
    }
}

enum StoreFiles {
    /// Deletes SwiftData's default store (and its WAL/SHM side files).
    static func removeDefaultStore() {
        let base = URL.applicationSupportDirectory.appending(path: "default.store")
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: base.path + suffix))
        }
    }
}

/// Onboarded, but the Keychain isn't readable yet (the phone hasn't been
/// unlocked since the app was prepared). Never shows onboarding by mistake.
struct WaitingForKeychainView: View {
    @Environment(IdentityStore.self) private var identityStore

    var body: some View {
        FillingScroll {
            VStack(alignment: .leading, spacing: 14) {
                KenniMark(size: 48).padding(.vertical, 24)
                Text(L("Unlock your iPhone to continue")).kenniHeading(40)
                Text(L("Your identity is protected until the phone is unlocked.")).kenniNote(19)
                Spacer(minLength: 20)
                Button(L("Try again")) { identityStore.retryLoadIfNeeded() }
                    .buttonStyle(.kenniPrimary)
            }
        }
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
    }
}
