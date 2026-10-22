import SwiftUI
import SwiftData

/// The local database couldn't be opened. Keys live in the Keychain, so wiping
/// the store loses contacts and history but never the identity.
struct StoreErrorView: View {
    let details: String
    @State private var confirmReset = false
    @State private var didReset = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.system(size: 56, weight: .semibold))
                .foregroundStyle(Color.kenniAmber)
                .accessibilityHidden(true)
            Text(L("KENNI couldn't open its data"))
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(didReset
                 ? L("Local data was cleared. Close KENNI completely and open it again.")
                 : L("Your identity is safe in the Keychain. Try restarting KENNI. If this keeps happening, clear the local data: contacts and history on this phone are removed, your identity stays."))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            if !didReset {
                Button(L("Clear local data")) { confirmReset = true }
                    .buttonStyle(KenniSecondaryButtonStyle(foreground: .kenniCoral))
            }
            Text(details)
                .font(.caption2.monospaced())
                .foregroundStyle(.tertiary)
                .lineLimit(3)
        }
        .padding(24)
        .background(Color.kenniBackground)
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
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "lock.iphone")
                .font(.system(size: 56, weight: .semibold))
                .foregroundStyle(KenniGradient.primary)
                .accessibilityHidden(true)
            Text(L("Unlock your iPhone to continue"))
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(L("Your identity is protected until the phone is unlocked."))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button(L("Try again")) { identityStore.retryLoadIfNeeded() }
                .buttonStyle(KenniPrimaryButtonStyle())
        }
        .padding(24)
        .background(Color.kenniBackground)
    }
}
