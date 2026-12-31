import SwiftUI
import SwiftData

/// Two people with their phones next to each other. Adds someone new, completes
/// an unfinished seal, or checks someone face to face. See `MeetSession` for
/// what the codes contain.
struct MeetView: View {
    /// The person this is about. Nil when adding whoever is there.
    private let contact: Contact?
    /// From "My seal", where the code is already on screen.
    private let givenSession: MeetSession?

    @Environment(IdentityStore.self) private var identityStore
    @Environment(AppLockManager.self) private var lock
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var profiles: [UserProfile]

    init(contact: Contact? = nil, session: MeetSession? = nil) {
        self.contact = contact
        givenSession = session
        _stage = State(initialValue: session == nil ? .show : .scan)
    }

    private enum Stage {
        /// Our code, for them to scan.
        case show
        case scan
        /// Someone new: look before adding. Then continue with `Proof`.
        case preview(IdentityBundle, then: Proof)
        /// Our signed reply to their code.
        case reply(String, for: Contact)
        /// Their phone proved itself. `nonce` is set while they still want proof from us.
        case confirmed(Contact, wasComplete: Bool, nonce: Data?)
        /// Our proof, after theirs.
        case finish(String, for: Contact)
        /// Added, but nothing could be proven (KENNI 1.0).
        case added(Contact)
        /// KENNI 1.0: our challenge for them, and our answer to theirs.
        case oldChallenge
        case oldReply(String)
        case impostor(Contact)
    }

    private enum Proof {
        case none
        case weOwe(nonce: Data)
        case theyGave(nonce: Data?)
    }

    @State private var stage: Stage
    @State private var session: MeetSession?
    @State private var hint: MeetSession.Hint?
    @State private var isBusy = false

    var body: some View {
        content
            .onAppear(perform: start)
    }

    private func start() {
        guard session == nil else { return }
        session = givenSession ?? identityStore.identity.flatMap { identity in
            try? MeetSession(identity: identity, name: profiles.first?.name ?? "", expected: contact.map {
                .init(key: $0.idKey, name: $0.displayName, knowsNewFormat: $0.knowsNewFormat)
            })
        }
    }

    @ViewBuilder
    private var content: some View {
        switch stage {
        case .show: showCode
        case .scan: scan
        case .preview(let bundle, let proof):
            ContactPreview(bundle: bundle, method: .qr,
                           onAdd: { add(bundle, nickname: $0, then: proof) },
                           onCancel: { dismiss() })
        case .reply(let code, let person): reply(code, for: person)
        case .confirmed(let person, let wasComplete, let nonce):
            confirmed(person, wasComplete: wasComplete, nonce: nonce)
        case .finish(let code, let person):
            codeScreen(code, title: L("Now let %@ scan this", person.displayName),
                       text: L("That proves to %@ that it's really you.", person.displayName)) {
                Button(L("Done")) { dismiss() }
                    .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
            }
        case .added(let person): added(person)
        case .oldChallenge: oldChallenge
        case .oldReply(let code):
            codeScreen(code, title: L("Now let them scan this"),
                       text: L("That proves to them that it's really you.")) {
                Button(L("Done")) { dismiss() }
                    .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
            }
        case .impostor(let person):
            AlarmView(contact: person, title: L("This isn't %@'s phone", person.displayName),
                      message: L("It answered, but not with the key you saved for %@.", person.displayName),
                      firstStep: L("Stop here. You don't owe an explanation."), onDone: { dismiss() })
        }
    }

    // MARK: Our code

    private var showCode: some View {
        codeScreen((try? session?.card()) ?? "",
                   title: contact.map { L("Let %@ scan this", $0.displayName) } ?? L("Let them scan this"),
                   text: L("They open KENNI, tap My seal, then Scan their seal.")) {
            Button(contact.map { L("Then scan %@'s phone", $0.displayName) } ?? L("Or scan their phone")) {
                go(.scan)
            }
            .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
            if let contact, !contact.knowsNewFormat {
                Button(L("%@ has an older KENNI", contact.displayName)) { go(.oldChallenge) }
                    .buttonStyle(.kenni(.plain(.white), height: 48))
            }
        }
    }

    private func codeScreen(_ code: String, title: String, text: String,
                            @ViewBuilder buttons: () -> some View) -> some View {
        let buttons = buttons()
        return FloodScreen(color: PersonColor.own.base, shrinksSeal: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    BackButton(fill: .white, foreground: .kenniInkFixed, isClose: true)
                    Spacer()
                }
                Text(title).kenniHeading(40)
                if let key = identityStore.identity?.publicKey, !code.isEmpty {
                    QRCodeView(content: code, sealKey: key)
                        .frame(maxWidth: 350)
                        .frame(maxWidth: .infinity)
                }
                Text(text).kenniBody(19)
                Spacer(minLength: 8)
                buttons
            }
        }
    }

    // MARK: Scanning

    private var scan: some View {
        FillingScroll {
            VStack(alignment: .leading, spacing: 16) {
                HStack { BackButton(isClose: true); Spacer() }
                Text(contact.map { L("Scan %@'s phone", $0.displayName) } ?? L("Scan their seal"))
                    .kenniHeading(40)
                ScannerView { handle($0) }
                if let hint {
                    NoteBox(icon: "info.circle.fill", text: text(for: hint))
                        .accessibilityAddTraits(.updatesFrequently)
                } else {
                    Text(L("Hold your phone over the code on their screen.")).kenniNote(18)
                }
                Spacer(minLength: 0)
            }
        }
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
        .sensoryFeedback(trigger: hint) { _, new in new == nil ? nil : .warning }
    }

    private func text(for hint: MeetSession.Hint) -> String {
        let name = contact?.displayName ?? ""
        return switch hint {
        case .notKenni: L("That isn't a KENNI code. Keep going, the camera is still on.")
        case .ownCode: L("That's your own code. Scan the one on their phone.")
        case .olderCode: L("That's an older code. Ask them to scan yours again and show the new one.")
        case .otherPerson(let other): L("That's %@'s seal, not %@'s.", other, name)
        case .sameNameOtherKey: L("This seal says %@ too, but it isn't the one you saved. Don't trust it before you know why.", name)
        case .openPersonFirst: L("That code is from an older KENNI. Open the person first, then choose Face to face.")
        case .outdatedFormat: L("That's an outdated code, although %@ has the current KENNI. Scan the seal under My seal instead.", name)
        }
    }

    private func handle(_ code: String) {
        guard case .scan = stage, !isBusy, let session else { return }
        switch session.read(code) {
        case .hint(let new):
            hint = new
        case .impostor:
            guard let contact else { return }
            record(.failed, for: contact)
            go(.impostor(contact))
        case .card(let bundle, let nonce):
            meet(bundle, then: .weOwe(nonce: nonce))
        case .plainCard(let bundle):
            meet(bundle, then: .none)
        case .proved(let bundle, let key, let nonce):
            if let bundle {
                meet(bundle, then: .theyGave(nonce: nonce))
            } else if let known = ContactBook.contact(for: key, in: modelContext) {
                proven(known, nonce: nil, usingNewFormat: code.hasPrefix(MeetFinish.qrPrefix))
            }
        case .oldChallenge(let challenge):
            answerOldChallenge(challenge)
        }
    }

    // MARK: Next steps

    /// Someone we know goes straight on; someone new is shown first.
    private func meet(_ bundle: IdentityBundle, then proof: Proof) {
        if ContactBook.contact(for: bundle.id, in: modelContext) != nil {
            add(bundle, nickname: nil, then: proof)
        } else {
            go(.preview(bundle, then: proof))
        }
    }

    private func add(_ bundle: IdentityBundle, nickname: String?, then proof: Proof) {
        guard let person = try? ContactBook.save(bundle, method: .qr, nickname: nickname,
                                                 in: modelContext) else {
            hint = .notKenni
            go(.scan)
            return
        }
        switch proof {
        case .none:
            go(.added(person))
        case .weOwe(let nonce):
            prove(to: person, nonce: nonce) { try $0.reply(to: person.idKey, nonce: nonce) } onSuccess: {
                go(.reply($0, for: person))
            }
        case .theyGave(let nonce):
            proven(person, nonce: nonce, usingNewFormat: true)
        }
    }

    private func proven(_ person: Contact, nonce: Data?, usingNewFormat: Bool) {
        let wasComplete = person.isSealComplete
        ContactBook.completeSeal(of: person, usingNewFormat: usingNewFormat, in: modelContext)
        record(.passed, for: person)
        go(.confirmed(person, wasComplete: wasComplete, nonce: nonce))
    }

    /// Signing in your name is exactly what Face ID is for.
    private func prove(to person: Contact, nonce: Data, make: @escaping (MeetSession) throws -> String,
                       onSuccess: @escaping (String) -> Void) {
        guard !isBusy, let session else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            guard await lock.authenticate(reason: L("Confirm that it is really you")),
                  let code = try? make(session) else {
                if case .preview = stage { go(.added(person)) }
                return
            }
            onSuccess(code)
        }
    }

    private func reply(_ code: String, for person: Contact) -> some View {
        codeScreen(code, title: L("Now let %@ scan this", person.displayName),
                   text: person.isSealComplete
                       ? L("That proves to %@ that it's really you.", person.displayName)
                       : L("Then scan the code that appears on %@'s phone. That completes both seals.", person.displayName)) {
            if person.isSealComplete {
                Button(L("Done")) { dismiss() }
                    .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
                Button(L("Check %@ too", person.displayName)) { go(.scan) }
                    .buttonStyle(.kenni(.outlined(.white)))
            } else {
                Button(L("Scan %@'s phone", person.displayName)) { go(.scan) }
                    .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
            }
        }
    }

    private func confirmed(_ person: Contact, wasComplete: Bool, nonce: Data?) -> some View {
        ConfirmedView(contact: person,
                      title: wasComplete ? L("It's really %@", person.displayName)
                                         : L("%@'s seal is complete", person.displayName),
                      onDone: { dismiss() }) {
            Text(wasComplete
                 ? L("%@'s phone just proved that it holds the key you saved.", person.displayName)
                 : L("From now on, a check really means it's %@.", person.displayName))
                .kenniBody(20)
            if let nonce {
                Button(L("Show %@ it's you, too", person.displayName)) {
                    prove(to: person, nonce: nonce) { try $0.finish(for: person.idKey, nonce: nonce) } onSuccess: {
                        go(.finish($0, for: person))
                    }
                }
                .buttonStyle(.kenni(.outlined(.white)))
                .disabled(isBusy)
                .padding(.top, 6)
            }
        }
        .sensoryFeedback(.success, trigger: person.idKey, condition: { _, _ in true })
    }

    private func added(_ person: Contact) -> some View {
        PersonResult(contact: person, title: L("%@ is added", person.displayName),
                     text: person.isSealComplete
                         ? L("Their card is up to date now.")
                         : L("The seal is still unfinished. To complete it, open %@ and tap Complete it face to face.",
                             person.displayName)) { dismiss() }
    }

    // MARK: KENNI 1.0

    private var oldChallenge: some View {
        codeScreen(session?.oldChallenge.qrString ?? "",
                   title: contact.map { L("Let %@ scan this", $0.displayName) } ?? "",
                   text: L("In the older KENNI: open you as a contact, tap Verify in person, then Prove it's you.")) {
            Button(L("Then scan their reply")) { go(.scan) }
                .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
        }
    }

    private func answerOldChallenge(_ challenge: VerifyChallenge) {
        guard let contact else { return }
        prove(to: contact, nonce: challenge.n) { session in
            try VerifyResponse.make(challenge: challenge, identity: session.identity).qrString
        } onSuccess: { go(.oldReply($0)) }
    }

    // MARK: Small things

    private func go(_ next: Stage) {
        if case .scan = next {} else { hint = nil }
        stage = next
    }

    private func record(_ outcome: VerificationOutcome, for person: Contact) {
        VerificationLog.record(.inPerson, outcome: outcome, contact: person, in: modelContext,
                               identity: identityStore.identity)
    }
}
