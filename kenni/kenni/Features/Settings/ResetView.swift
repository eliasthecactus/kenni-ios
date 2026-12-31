import SwiftUI
import SwiftData

/// Reset flow with two clearly-warned options:
/// - Start fresh:  wipes keys (device + iCloud Keychain), contacts and profile.
/// - Re-run setup: keeps your keys so you can restore them; just redoes onboarding.
struct ResetView: View {
    @Environment(IdentityStore.self) private var identityStore
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var confirmWipe = false
    @State private var isWorking = false

    var body: some View {
        FillingScroll {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    BackButton(isClose: true).disabled(isWorking)
                    Spacer()
                }
                Text(L("Start over")).kenniHeading(44)
                option(L("Go through the setup again"),
                       L("Your key stays safe in the Keychain, and your people stay on this phone. You can get your seal back or make a new one.")) {
                    Button(L("Set up again")) { Task { await setUpAgain() } }
                        .buttonStyle(.kenniPrimary)
                }
                option(L("Erase everything"),
                       L("Deletes your seal from this phone and from iCloud Keychain, all your people, and everything the KENNI server has. Only your recovery phrase on paper could bring the seal back.")) {
                    Button { confirmWipe = true } label: {
                        if isWorking { ProgressView() } else { Text(L("Erase everything")) }
                    }
                    .buttonStyle(.kenniDanger)
                }
                Spacer(minLength: 0)
            }
            .disabled(isWorking)
        }
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
        .confirmationDialog(L("Erase everything?"), isPresented: $confirmWipe,
                            titleVisibility: .visible) {
            Button(L("Erase everything"), role: .destructive) {
                Task { await wipeEverything() }
            }
        } message: {
            Text(L("This can't be undone."))
        }
    }

    private func option(_ title: String, _ text: String,
                        @ViewBuilder button: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.kenni(22, .heavy)).fixedSize(horizontal: false, vertical: true)
            Text(text).kenniNote(17)
            button().padding(.top, 4)
        }
        .padding(18)
        .background(Color.kenniFill, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func setUpAgain() async {
        isWorking = true
        // Stops pushes for the current identity to this phone.
        if let identity = identityStore.identity, let token = PushDebug.token {
            try? await APIClient(identity: identity).unregisterDevice(apnsToken: token)
        }
        RelaySync.shared.reset()
        identityStore.reset(wipeKeychain: false)
        dismiss()
    }

    private func wipeEverything() async {
        isWorking = true
        // First, so that no upload that's still waiting brings the backup back.
        RelaySync.shared.reset()
        // Ask the relay to forget every identity on this phone (best effort:
        // offline erasing still works locally).
        for record in SeedVault.allIdentities() {
            if let identity = try? KenniIdentity(entropy: record.entropy) {
                try? await APIClient(identity: identity).eraseEverything()
            }
        }
        try? modelContext.delete(model: UserProfile.self)
        try? modelContext.delete(model: Contact.self)
        try? modelContext.delete(model: VerificationRecord.self)
        try? modelContext.save()
        ContactBackup.forgetAllRemovals()
        identityStore.reset(wipeKeychain: true)
        dismiss()
    }
}
