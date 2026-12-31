import SwiftUI
import SwiftData

/// Spoken 6-digit codes: a check with no internet on either phone, powered by
/// the secret both phones derive from the exchanged keys.
struct SpokenCodeView: View {
    let contact: Contact
    @Environment(IdentityStore.self) private var identityStore
    @Environment(AppLockManager.self) private var lock
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    enum Role { case checking, proving }
    private static let maximumTries = 3

    @State private var role: Role = .checking
    // Checking
    @State private var challenge = OfflineCodes.randomChallenge()
    @State private var reply = ""
    @State private var wrongTries = 0
    @State private var passed: Bool?
    // Proving
    @State private var heard = ""
    @State private var myReply: String?
    @State private var isAuthenticating = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        switch passed {
        case true:
            ConfirmedView(contact: contact,
                          title: contact.isSealComplete
                              ? L("It's really %@", contact.displayName)
                              : L("%@'s phone knew the code", contact.displayName),
                          onDone: { dismiss() }) {
                Text(L("Only %@'s phone can work out that reply.", contact.displayName)).kenniBody(20)
                Text(contact.isSealComplete
                     ? L("KENNI confirms the person, not the request. If it's about money or codes, still ask why.")
                     : L("You've never met with KENNI, so this only proves it's whoever sent you %@'s link.",
                         contact.displayName))
                    .kenniBody(17)
            }
            .sensoryFeedback(.success, trigger: passed, condition: { _, _ in true })
        case false:
            AlarmView(contact: contact, title: L("This isn't %@. Hang up.", contact.displayName),
                      message: L("Three wrong codes. Only %@'s own phone knows the right one.",
                                 contact.displayName),
                      firstStep: L("End the call. You don't owe an explanation."),
                      onDone: { dismiss() })
        default:
            page
        }
    }

    private var page: some View {
        FillingScroll {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    BackButton()
                    Spacer()
                    SealView(key: contact.idKey, size: 64, color: contact.color.tint(scheme), line: 1.1,
                             condition: contact.sealCondition)
                }
                Text(L("Check %@ by voice", contact.displayName)).kenniHeading(40)
                SegmentedChoice(selection: $role, options: [
                    (.checking, L("I'm checking")), (.proving, L("I'm proving")),
                ])
                switch role {
                case .checking: checking
                case .proving: proving
                }
                Spacer(minLength: 16)
                Text(L("Works with no internet on either phone. The code changes every time.")).kenniNote()
            }
        }
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
        .scrollDismissesKeyboard(.interactively)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.kenni(21, .heavy))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
    }

    // MARK: Checking

    @ViewBuilder
    private var checking: some View {
        label(L("Read this to %@", contact.displayName))
        CodeDisplay(code: challenge, color: contact.color.base)
        label(L("Type what %@ says back", contact.displayName))
        CodeField(code: $reply, label: L("Their 6-digit reply"), focused: $fieldFocused)
            .onChange(of: reply) { _, value in
                if value.count == 6 { check(value) }
            }
        if wrongTries > 0 {
            Text(L("Wrong code. Try %d of %d.", wrongTries + 1, Self.maximumTries))
                .font(.kenni(17, .semibold))
                .foregroundStyle(Color.kenniDanger)
        }
    }

    private func check(_ answer: String) {
        guard let identity = identityStore.identity,
              let secret = try? contact.pairwiseSecret(with: identity) else { return }
        let expected = OfflineCodes.response(secret: secret, responderKey: contact.idKey,
                                             challenge: challenge)
        if answer == expected {
            fieldFocused = false
            record(.passed)
            passed = true
            return
        }
        wrongTries += 1
        reply = ""
        if wrongTries >= Self.maximumTries {
            fieldFocused = false
            record(.failed)
            passed = false
        }
    }

    // MARK: Proving

    @ViewBuilder
    private var proving: some View {
        label(L("Type the code %@ reads out", contact.displayName))
        CodeField(code: $heard, label: L("Their 6-digit code"), focused: $fieldFocused)
            .onChange(of: heard) { _, value in
                myReply = nil
                if value.count == 6 {
                    fieldFocused = false
                    Task { await prove(value) }
                }
            }
        if let myReply {
            label(L("Then say this back"))
            CodeDisplay(code: myReply, color: PersonColor.own.base)
        } else if heard.count == 6 {
            Button(L("Show my reply")) { Task { await prove(heard) } }
                .buttonStyle(.kenniPrimary)
                .disabled(isAuthenticating)
        }
    }

    private func prove(_ code: String) async {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        guard await lock.authenticate(reason: L("Confirm that it is really you")),
              code == heard, let identity = identityStore.identity,
              let secret = try? contact.pairwiseSecret(with: identity) else { return }
        myReply = OfflineCodes.response(
            secret: secret, responderKey: identity.publicKey,
            challenge: code)
    }

    private func record(_ outcome: VerificationOutcome) {
        VerificationLog.record(.offline, outcome: outcome, contact: contact, in: modelContext,
                               identity: identityStore.identity)
    }
}
