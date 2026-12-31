import SwiftUI
import SwiftData
import LocalAuthentication
import UIKit

struct SettingsView: View {
    @Environment(IdentityStore.self) private var identityStore
    @Environment(AppLockManager.self) private var lock
    @Environment(AppPreferences.self) private var preferences
    @Environment(LanguageStore.self) private var languageStore
    @Environment(\.dismiss) private var dismiss
    @Query private var profiles: [UserProfile]

    @State private var iCloudBackup = false
    @State private var contactBackup = false
    @State private var isChangingBackup = false
    @State private var backupMessage: String?
    @State private var revealedPhrase: [String]?
    @State private var showReset = false
    @State private var lockMethod: AppLockManager.Method?
    @State private var showSetPIN = false
    @State private var versionTaps = 0

    private let benavoURL = URL(string: "https://benavo.ch")!
    private let privacyURL = URL(string: "https://benavo.ch/apps/kenni")!
    private let featureRequestURL = URL(string: "mailto:kenni@benavo.ch?subject=KENNI%20feature%20request")!

    var body: some View {
        NavigationStack {
            List {
                youSection
                simpleModeSection
                backupSection
                phraseSection
                lockSection
                aboutSection
                resetSection
            }
            .scrollContentBackground(.hidden)
            .kenniPage(L("Settings"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("Done")) { dismiss() }
                }
            }
        }
        .onAppear {
            iCloudBackup = identityStore.iCloudEnabledForActive
            contactBackup = RelaySync.shared.isBackupEnabled
            lockMethod = lock.method
        }
        .onChange(of: lock.isLocked) { _, isLocked in
            if isLocked { revealedPhrase = nil }
        }
        .fullScreenCover(isPresented: $showReset) { ResetView() }
        .sheet(isPresented: $showSetPIN) {
            SetPINSheet { pin in
                try lock.setPIN(pin)
                lockMethod = .pin
            }
        }
    }

    // MARK: You

    private var youSection: some View {
        section(nil, footer: L("The fingerprint is the exact version of your seal. People can compare it with the one they have.")) {
            NavigationLink { EditProfileView() } label: {
                row(L("Your name"), profiles.first?.name ?? "")
            }
            NavigationLink { LanguageList() } label: {
                row(L("Language"), languageStore.language.nativeName)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Fingerprint"))
                FingerprintText(fingerprint: identityStore.identity?.fingerprint ?? "", size: 16)
                    .foregroundStyle(Color.kenniSecondary)
            }
        }
    }

    private var simpleModeSection: some View {
        @Bindable var preferences = preferences
        return section(nil, footer: L("Large text, one big block per person, and a button that asks family for help. Good for parents and grandparents.")) {
            Toggle(L("Simple mode"), isOn: $preferences.simpleMode)
        }
    }

    // MARK: Backup

    private var backupSection: some View {
        section(L("If you lose this phone"), footer: backupFooter) {
            Toggle(isOn: Binding(get: { iCloudBackup }, set: { setKeyBackup($0) })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("My key"))
                    quiet(iCloudBackup ? L("In your iCloud Keychain, end-to-end encrypted")
                                       : L("Only on this phone and on your paper"))
                }
            }
            Toggle(isOn: Binding(get: { contactBackup }, set: { setContactBackup($0) })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("My people"))
                    quiet(contactBackupState)
                }
            }
            .disabled(isChangingBackup)
        }
    }

    private var contactBackupState: String {
        guard contactBackup else { return L("Only on this phone") }
        return switch RelaySync.shared.backupState {
        case .off, .saving: L("Saving")
        case .saved(let date): L("Saved %@", RelativeTime.text(from: date, to: .now))
        case .failed: L("Couldn't be saved. KENNI tries again on its own.")
        }
    }

    private var backupFooter: String {
        backupMessage ?? L("Your people are locked with your key before they leave this phone. KENNI can't read them.")
    }

    private func setKeyBackup(_ enabled: Bool) {
        Task {
            guard await lock.authenticate(reason: L("Confirm to change the backup")) else { return }
            identityStore.setICloudBackupForActive(enabled)
            iCloudBackup = identityStore.iCloudEnabledForActive
        }
    }

    private func setContactBackup(_ enabled: Bool) {
        backupMessage = nil
        guard enabled else {
            contactBackup = false
            RelaySync.shared.disableBackup()
            return
        }
        contactBackup = true
        isChangingBackup = true
        Task {
            defer { isChangingBackup = false }
            switch await RelaySync.shared.enableBackup() {
            case .restored(let count) where count > 0:
                backupMessage = count == 1 ? L("1 person came back from an earlier backup.")
                                           : L("%d people came back from an earlier backup.", count)
            case .restored, .none:
                break
            case .failed:
                contactBackup = false
                backupMessage = L("That didn't work. Check your connection and try again.")
            }
        }
    }

    // MARK: Recovery phrase

    private var phraseSection: some View {
        section(L("Recovery phrase"), footer: L("KENNI will never ask you for these words. Anyone who does is a scammer.")) {
            if let words = revealedPhrase {
                PhraseGrid(words: words)
                button(L("Hide")) { revealedPhrase = nil }
            } else {
                button(L("Show the 12 words")) {
                    Task {
                        // Always asks again, whatever the lock method: these words are the identity.
                        if await lock.authenticate(reason: L("Show the recovery phrase")) {
                            revealedPhrase = identityStore.identity?.mnemonic
                        }
                    }
                }
            }
        }
    }

    // MARK: App lock

    private var lockSection: some View {
        section(L("App lock"), footer: L("KENNI asks before anything is confirmed in your name.")) {
            row(L("Unlock with"), lockMethod == .pin ? L("KENNI PIN") : lock.deviceAuthName)
            if lock.deviceAuthAvailable, lockMethod == .pin {
                button(L("Use %@ instead", lock.deviceAuthName)) {
                    Task {
                        // Needs the PIN first, the same as the other way round.
                        guard await lock.authenticate(reason: L("Confirm to change the app lock")),
                              await lock.switchToDeviceAuth(reason: L("Protect KENNI")) else { return }
                        lockMethod = .deviceAuth
                    }
                }
            }
            // Changing how KENNI is unlocked needs the current unlock first.
            // Otherwise anyone holding the open app could set their own PIN.
            button(lockMethod == .pin ? L("Change the PIN") : L("Use a KENNI PIN instead")) {
                Task {
                    if await lock.authenticate(reason: L("Confirm to change the app lock")) {
                        showSetPIN = true
                    }
                }
            }
        }
    }

    // MARK: About

    private var aboutSection: some View {
        section(L("About")) {
            link(L("Privacy and how it works"), privacyURL)
            link(L("Suggest something"), featureRequestURL)
            link(L("More apps by benavo"), benavoURL)
            row(L("Version"), Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                .contentShape(Rectangle())
                // Seven taps reveal the hidden diagnostics.
                .onTapGesture { versionTaps += 1 }
                .sensoryFeedback(.success, trigger: versionTaps) { _, taps in taps == 7 }
            if versionTaps >= 7 {
                NavigationLink { DebugInfoView() } label: { Text(verbatim: "Debug info") }
            }
        }
    }

    private var resetSection: some View {
        section(nil) {
            Button {
                Task {
                    if await lock.authenticate(reason: L("Confirm to start over")) { showReset = true }
                }
            } label: {
                Text(L("Start over")).foregroundStyle(Color.kenniDanger)
            }
        }
    }

    // MARK: Building blocks

    private func section(_ title: String?, footer: String? = nil,
                         @ViewBuilder content: () -> some View) -> some View {
        Section {
            content()
                .font(.kenni(18, .semibold))
                .foregroundStyle(Color.kenniInk)
                .tint(PersonColor.own.base)
                .padding(.vertical, 5)
                .listRowBackground(Color.kenniFill)
        } header: {
            if let title {
                Text(title)
                    .font(.kenni(19, .heavy))
                    .foregroundStyle(Color.kenniInk)
                    .textCase(nil)
            }
        } footer: {
            if let footer {
                Text(footer).font(.kenni(15)).foregroundStyle(Color.kenniSecondary)
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        LabeledContent {
            Text(value).font(.kenni(18)).foregroundStyle(Color.kenniSecondary)
        } label: {
            Text(label)
        }
    }

    private func quiet(_ text: String) -> some View {
        Text(text)
            .font(.kenni(15))
            .foregroundStyle(Color.kenniSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).underline() }
    }

    private func link(_ title: String, _ url: URL) -> some View {
        Link(destination: url) {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.kenniSecondary)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Small sheet to set or change the 6-digit KENNI PIN.
struct SetPINSheet: View {
    let onSet: (String) throws -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                NewPINForm { pin in
                    try onSet(pin)
                    dismiss()
                }
                .padding(20)
            }
            .kenniPage(L("Choose a 6-digit PIN"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("Cancel")) { dismiss() }
                }
            }
        }
    }
}
