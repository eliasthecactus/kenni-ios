import SwiftUI
import SwiftData
import LocalAuthentication

/// Full-screen question when a contact checks whether it's really you. Shows who
/// asks and about which conversation; answering signs exactly that, behind
/// Face ID or the KENNI PIN.
struct IncomingRequestView: View {
    let requestID: String
    let onClose: () -> Void
    @Environment(IdentityStore.self) private var identityStore
    @Environment(AppLockManager.self) private var lock
    @Environment(\.modelContext) private var modelContext

    enum Phase {
        case loading
        case prompt(VerifyRequestEnvelope, Contact)
        case stranger(Data)
        case answered(Bool, Contact)
        case answeredElsewhere
        case blocked
        case expired
        case tampered(Contact)
        case failed
    }

    @State private var phase: Phase = .loading
    @State private var isAnswering = false

    var body: some View {
        content
            .task(id: requestID) { await load() }
            .sensoryFeedback(.success, trigger: isAnswered) { _, new in new }
    }

    private var isAnswered: Bool {
        if case .answered = phase { return true }
        return false
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            ProgressView()
                .tint(.kenniInk)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.kenniGround.ignoresSafeArea())
        case .prompt(let envelope, let contact):
            prompt(envelope, from: contact)
        case .answered(let saidYes, let contact):
            answered(saidYes, contact)
        case .stranger(let key):
            stranger(key)
        case .answeredElsewhere:
            message(title: L("Already answered"),
                    text: L("This question was already answered, here or on another phone of yours. If that wasn't you, someone else has your recovery phrase."))
        case .blocked:
            message(title: L("Blocked"), text: L("This key can't reach you any more."))
        case .expired:
            message(title: L("Too late"),
                    text: L("Questions are only valid for 90 seconds. If you're still talking, they can ask again."))
        case .tampered(let contact):
            message(title: L("Don't answer this one"),
                    text: L("This question came in an outdated format, although %@ uses the current one. Someone may have changed it on the way. Ask %@ to try again.",
                            contact.displayName, contact.displayName))
        case .failed:
            message(title: L("Couldn't load the question"),
                    text: L("Check your connection and open the notification again."))
        }
    }

    // MARK: The question

    private func prompt(_ envelope: VerifyRequestEnvelope, from contact: Contact) -> some View {
        VStack(spacing: 0) {
            SealPage {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        CircleButton(icon: "xmark", label: L("Close"), fill: .white,
                                     foreground: .kenniInkFixed, action: onClose)
                        Spacer()
                    }
                    FittingSeal(size: 290) {
                        SealView(key: contact.idKey, size: $0, color: contact.color.line, line: 0.65,
                                 condition: contact.sealCondition)
                    }
                        .padding(.top, -24)
                    Spacer(minLength: 8)
                    Text(question(envelope, contact)).kenniHeading(42)
                    Text(explanation(envelope, contact)).kenniBody(20)
                }
            }
            .foregroundStyle(.white)
            .background(contact.color.base.ignoresSafeArea())
            VStack(spacing: 12) {
                Button(L("Yes, that's me")) { answer(true, envelope, contact) }
                    .buttonStyle(.kenni(.filled(.kenniInk, text: .kenniGround), height: 66, fontSize: 21))
                Button(L("No, someone's pretending")) { answer(false, envelope, contact) }
                    .buttonStyle(.kenni(.outlined(.kenniDanger), height: 66, fontSize: 21))
                Text(signingNote(envelope, contact))
                    .font(.kenni(16))
                    .foregroundStyle(Color.kenniSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            .disabled(isAnswering)
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity)
            .background(Color.kenniGround.ignoresSafeArea(edges: .bottom))
        }
        .statusBarStyle(.lightContent)
    }

    private func question(_ envelope: VerifyRequestEnvelope, _ contact: Contact) -> String {
        envelope.channel?.question(asker: contact.displayName)
            ?? L("Are you in touch with %@ right now?", contact.displayName)
    }

    private func explanation(_ envelope: VerifyRequestEnvelope, _ contact: Contact) -> String {
        envelope.channel?.explanation(asker: contact.displayName)
            ?? L("%@ uses an older KENNI, so it doesn't say whether it's about a call or a message.", contact.displayName)
    }

    private func signingNote(_ envelope: VerifyRequestEnvelope, _ contact: Contact) -> String {
        guard envelope.isBound else { return L("Say yes only if you're talking to %@ yourself.", contact.displayName) }
        return switch (lock.method, lock.biometryType) {
        case (.pin, _): L("You confirm with your KENNI PIN. The answer is signed for %@ and this conversation only.", contact.displayName)
        case (_, .faceID): L("You confirm with Face ID. The answer is signed for %@ and this conversation only.", contact.displayName)
        case (_, .touchID): L("You confirm with Touch ID. The answer is signed for %@ and this conversation only.", contact.displayName)
        default: L("You confirm with your passcode. The answer is signed for %@ and this conversation only.", contact.displayName)
        }
    }

    // MARK: Afterwards

    private func answered(_ saidYes: Bool, _ contact: Contact) -> some View {
        Group {
            if saidYes {
                ConfirmedView(contact: contact, title: L("Done. %@ knows it's you.", contact.displayName),
                              onDone: onClose) {
                    Text(L("Your answer only counts for %@ and this conversation.", contact.displayName))
                        .kenniBody(20)
                }
            } else {
                FloodScreen(color: PersonColor.danger.base) {
                    VStack(alignment: .leading, spacing: 14) {
                        FittingSeal(size: 226) {
                            SealView(key: identityStore.identity?.publicKey ?? Data(), size: $0,
                                     color: PersonColor.danger.line, line: 0.9, condition: .broken)
                        }
                        Text(L("%@ has been warned", contact.displayName)).kenniHeading(46)
                        Text(L("Someone is pretending to be you. Call %@ and tell your family, they may be next.",
                               contact.displayName)).kenniBody(20)
                        Spacer(minLength: 20)
                        CallButton(contact: contact, title: L("Call %@", contact.displayName),
                                   style: .kenni(.filled(.white, text: PersonColor.danger.base)))
                        Button(L("Done")) { onClose() }.buttonStyle(.kenni(.outlined(.white)))
                    }
                }
            }
        }
    }

    /// Unknown key: no stored contact to anchor trust — don't engage.
    private func stranger(_ key: Data) -> some View {
        page {
            Text(L("Someone you don't know is asking")).kenniHeading(40)
            Text(L("KENNI only works between people who exchanged seals. It's safest to ignore this.")).kenniNote(19)
            FactRow(label: L("Fingerprint")) {
                FingerprintText(fingerprint: KenniIdentity.fingerprint(of: key), size: 15)
            }
            Spacer(minLength: 20)
            Button(L("Ignore")) { onClose() }.buttonStyle(.kenniPrimary)
            Button(L("Block")) { Task { await block(key) } }.buttonStyle(.kenniDanger)
        }
    }

    private func message(title: String, text: String) -> some View {
        page {
            Text(title).kenniHeading(40)
            Text(text).kenniNote(19)
            Spacer(minLength: 20)
            Button(L("Done")) { onClose() }.buttonStyle(.kenniPrimary)
        }
    }

    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        let content = content()
        return FillingScroll {
            VStack(alignment: .leading, spacing: 14) {
                HStack { CircleButton(icon: "xmark", label: L("Close"), action: onClose); Spacer() }
                    .padding(.bottom, 24)
                content
            }
        }
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
    }

    // MARK: Actions

    private func load() async {
        guard let identity = identityStore.identity else {
            phase = .failed
            return
        }
        do {
            let envelope = try await IncomingRequests.load(requestID: requestID, identity: identity)
            guard let contact = ContactBook.contact(for: envelope.from, in: modelContext) else {
                phase = .stranger(envelope.from)
                return
            }
            if envelope.isBound {
                ContactBook.markNewFormat(contact, in: modelContext)
            } else if contact.knowsNewFormat {
                phase = .tampered(contact)
                return
            }
            phase = .prompt(envelope, contact)
        } catch IncomingRequests.Failure.expired {
            phase = .expired
        } catch IncomingRequests.Failure.answered {
            phase = .answeredElsewhere
        } catch {
            phase = .failed
        }
    }

    private func answer(_ saidYes: Bool, _ envelope: VerifyRequestEnvelope, _ contact: Contact) {
        // Set before asking for Face ID or the PIN, so a second tap does nothing.
        guard let identity = identityStore.identity, !isAnswering else { return }
        isAnswering = true
        Task {
            defer { isAnswering = false }
            // Signing "it's me" in your name is exactly what the lock is for.
            guard await lock.authenticate(reason: L("Confirm that it is really you")) else { return }
            do {
                try await IncomingRequests.answer(envelope, confirmed: saidYes, identity: identity)
                phase = .answered(saidYes, contact)
            } catch IncomingRequests.Failure.expired {
                phase = .expired
            } catch IncomingRequests.Failure.answered {
                phase = .answeredElsewhere
            } catch {
                phase = .failed
            }
        }
    }

    private func block(_ key: Data) async {
        guard let identity = identityStore.identity else { return }
        do {
            try await APIClient(identity: identity).block(key: key)
            phase = .blocked
        } catch {
            phase = .failed
        }
    }
}
