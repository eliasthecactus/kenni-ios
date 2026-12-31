import SwiftUI

// MARK: - Backup choice

struct BackupChoiceView: View {
    @Environment(OnboardingModel.self) private var model

    var body: some View {
        @Bindable var model = model
        SetupPage(title: L("If you lose this phone"),
                  text: L("There is no password to reset. So decide now what a new phone can bring back.")) {
            choice(L("My key"), L("End-to-end encrypted in your own iCloud Keychain. KENNI never sees it."),
                   isOn: $model.iCloudBackup)
            choice(L("My people"), L("Your contacts, stored by KENNI but locked with your key. We can't read who they are."),
                   isOn: $model.contactBackup)
            if !model.iCloudBackup {
                NoteBox(icon: "exclamationmark.triangle.fill",
                        text: L("Then your recovery phrase on paper is the only way back."))
            }
        } buttons: {
            Text(L("You can change both at any time in the settings.")).kenniNote()
            Button(L("Continue")) { model.backupChosen() }
                .buttonStyle(.kenniPrimary)
        }
    }

    private func choice(_ title: String, _ text: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.kenni(20, .heavy))
                Text(text)
                    .font(.kenni(17))
                    .foregroundStyle(Color.kenniSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(PersonColor.own.base)
        .padding(18)
        .background(Color.kenniFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// MARK: - Recovery phrase display

struct RecoveryPhraseView: View {
    @Environment(OnboardingModel.self) private var model

    var body: some View {
        SetupPage(title: L("Write these 12 words on paper"),
                  text: L("They are your key. With them you can get your seal back on any phone.")) {
            if let words = model.draft?.mnemonic, words.count == 12 { PhraseGrid(words: words) }
            NoteBox(icon: "exclamationmark.triangle.fill",
                    text: L("Anyone with these words can pretend to be you. No screenshot, no photo, never tell anyone. KENNI will never ask for them."))
        } buttons: {
            Button(L("I wrote them down")) { model.path.append(.confirmPhrase) }
                .buttonStyle(.kenniPrimary)
        }
    }
}

struct PhraseGrid: View {
    let words: [String]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                 count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 0) {
            ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                HStack(spacing: 10) {
                    Text("\(index + 1)")
                        .font(.kenni(16))
                        .foregroundStyle(Color.kenniSecondary)
                        .frame(minWidth: 22, alignment: .trailing)
                    Text(word)
                        .font(.kenniMono(20))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 9)
                .overlay(alignment: .bottom) { Color.kenniLine.frame(height: 1) }
                .accessibilityElement(children: .combine)
            }
        }
        .privacySensitive()
    }
}

// MARK: - Confirm 3 random words

struct PhraseConfirmView: View {
    @Environment(OnboardingModel.self) private var model
    @State private var quizzes: [(position: Int, options: [String])] = []
    @State private var current = 0
    @State private var wrong = false

    var body: some View {
        SetupPage(title: quizzes.indices.contains(current)
                      ? L("Which one is word %d?", quizzes[current].position + 1) : "",
                  text: L("A quick look at your paper. Question %d of %d.", current + 1, max(quizzes.count, 1))) {
            if quizzes.indices.contains(current) {
                let quiz = quizzes[current]
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    ForEach(quiz.options, id: \.self) { option in
                        Button { choose(option, for: quiz.position) } label: {
                            Text(option)
                                .font(.kenniMono(19))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                        .buttonStyle(.kenni(.outlined(.kenniInk), height: 64))
                    }
                }
            }
            if wrong {
                Text(L("Not that one. Have another look at your paper."))
                    .font(.kenni(18, .semibold))
                    .foregroundStyle(Color.kenniDanger)
            }
        } buttons: {}
        .onAppear(perform: buildQuizzes)
        .sensoryFeedback(.error, trigger: wrong) { _, new in new }
    }

    private func buildQuizzes() {
        guard quizzes.isEmpty, let words = model.draft?.mnemonic, words.count == 12,
              BIP39.wordlist.count == 2048 else { return }
        let positions = Array(0..<12).shuffled().prefix(3)
        quizzes = positions.map { position in
            var options: Set<String> = [words[position]]
            while options.count < 6 {
                if let candidate = BIP39.wordlist.randomElement(), !words.contains(candidate) {
                    options.insert(candidate)
                }
            }
            return (position, options.shuffled())
        }
    }

    private func choose(_ option: String, for position: Int) {
        guard let words = model.draft?.mnemonic else { return }
        wrong = option != words[position]
        guard !wrong else { return }
        if current + 1 < quizzes.count {
            current += 1
        } else {
            model.phraseConfirmed()
        }
    }
}

// MARK: - Restore (iCloud chooser or phrase; the phrase path is fully offline)

struct RestoreView: View {
    @Environment(OnboardingModel.self) private var model
    @State private var found: [StoredIdentity] = []
    @State private var phraseText = ""
    @State private var phraseError: String?
    @FocusState private var isTyping: Bool

    private var typedWords: [String] {
        phraseText.lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
    }

    var body: some View {
        SetupPage(title: L("Welcome back"),
                  text: found.isEmpty
                      ? L("Type the 12 words from your paper.")
                      : L("Your iCloud Keychain knows you. Pick your seal, or type the 12 words from your paper.")) {
            ForEach(found) { record in identityRow(record) }
            phraseEntry
        } buttons: {
            Button(L("Use these 12 words")) { restoreFromPhrase() }
                .buttonStyle(.kenniPrimary)
                .disabled(typedWords.count != 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { found = SeedVault.allIdentities() }
    }

    private func identityRow(_ record: StoredIdentity) -> some View {
        Button {
            Task {
                // The Keychain chooser needs no phrase, so it needs the phone's
                // owner: otherwise "re-run setup" would hand the identity to
                // anyone holding the unlocked phone.
                guard await DeviceOwner.confirm(reason: L("Confirm to restore this identity")),
                      let identity = try? KenniIdentity(entropy: record.entropy) else { return }
                model.restored(identity: identity, record: record, fromICloud: true)
            }
        } label: {
            HStack(spacing: 14) {
                SealView(key: Data(base64URLEncoded: record.id) ?? Data(), size: 64, color: .white, line: 1.3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.name.isEmpty ? L("My seal") : record.name).font(.kenni(22, .heavy))
                    Text(L("Last used %@", RelativeTime.text(from: record.lastUsedAt, to: .now)))
                        .font(.kenni(16))
                        .foregroundStyle(PersonColor.own.line)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 17, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(18)
            .background(PersonColor.own.base, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var phraseEntry: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(L("Your 12 words"), text: $phraseText, axis: .vertical)
                .font(.kenniMono(19, bold: false))
                .lineLimit(4...8)
                .padding(16)
                .background(Color.kenniFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($isTyping)
                .privacySensitive()
            Text(L("%d of 12 words", typedWords.count)).kenniNote()
            if let phraseError {
                Text(phraseError)
                    .font(.kenni(17, .semibold))
                    .foregroundStyle(Color.kenniDanger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func restoreFromPhrase() {
        isTyping = false
        do {
            let identity = try KenniIdentity(mnemonic: typedWords)
            phraseError = nil
            // Reuse the stored name/last-used if this identity is already known here.
            let record = SeedVault.identity(id: identity.idString)
            model.restored(identity: identity, record: record, fromICloud: false)
        } catch BIP39Error.unknownWord(let word) {
            phraseError = L("“%@” isn't one of the possible words. Check the spelling.", word)
        } catch {
            phraseError = L("These words don't fit together. At least one is wrong or in the wrong place.")
        }
    }
}
