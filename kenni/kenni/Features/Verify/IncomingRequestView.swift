import SwiftUI
import SwiftData
import CryptoKit

/// Full-screen prompt when someone asks "is it really you?". Answering signs
/// the reply with the identity key — behind Face ID or the KENNI PIN.
struct IncomingRequestView: View {
    let requestID: String
    @Environment(IdentityStore.self) private var identityStore
    @Environment(AppLockManager.self) private var lock
    @Environment(\.dismiss) private var dismiss
    @Query private var contacts: [Contact]

    enum Phase {
        case loading
        case prompt(VerifyRequestEnvelope, Contact?)
        case answered(Bool)
        case blocked
        case expired
        case failed
    }

    @State private var phase: Phase = .loading
    @State private var isAnswering = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                switch phase {
                case .loading:
                    ProgressView()
                case .prompt(let envelope, let contact):
                    prompt(envelope: envelope, contact: contact)
                case .answered(let saidYes):
                    done(saidYes: saidYes)
                case .blocked:
                    info(icon: "hand.raised.fill",
                         title: L("Blocked"),
                         text: L("Requests from this key won't reach you anymore."))
                case .expired:
                    info(icon: "clock.badge.xmark",
                         title: L("This request expired"),
                         text: L("Verification requests are only valid for 90 seconds."))
                case .failed:
                    info(icon: "exclamationmark.triangle.fill",
                         title: L("Couldn't load the request"),
                         text: L("Check your connection and try again from the notification."))
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.kenniBackground)
            .navigationTitle(L("Is it really you?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("Close")) { dismiss() }
                }
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private func prompt(envelope: VerifyRequestEnvelope, contact: Contact?) -> some View {
        Spacer()
        if let contact {
            Text(contact.initials)
                .font(.title.bold())
                .frame(width: 84, height: 84)
                .background(Color.kenniCard, in: Circle())
                .overlay(Circle().strokeBorder(KenniGradient.brand.opacity(0.7), lineWidth: 2))
                .accessibilityHidden(true)
            Text(L("%@ wants to be sure it's really you.", contact.displayName))
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(L("Are you in contact with them right now — call, chat or in person?"))
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            VStack(spacing: 12) {
                Button {
                    Task { await answer(true, envelope: envelope) }
                } label: {
                    Label(L("Yes, it's me"), systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(KenniPrimaryButtonStyle(fill: .kenniCyan))

                Button {
                    Task { await answer(false, envelope: envelope) }
                } label: {
                    Label(L("No, that's not me"), systemImage: "xmark.octagon.fill")
                }
                .buttonStyle(KenniSecondaryButtonStyle(foreground: .kenniCoral))
            }
            .disabled(isAnswering)
        } else {
            // Unknown key: no stored contact to anchor trust — don't engage.
            Image(systemName: "questionmark.circle.dashed")
                .font(.system(size: 64))
                .foregroundStyle(Color.kenniAmber)
                .accessibilityHidden(true)
            Text(L("Request from someone not in your contacts"))
                .font(.title3.bold())
                .multilineTextAlignment(.center)
            FingerprintBadge(fingerprint: KenniIdentity.fingerprint(of: envelope.from))
            Text(L("KENNI only verifies people you exchanged keys with. It's safest to ignore this."))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button(L("Ignore")) { dismiss() }
                .buttonStyle(KenniSecondaryButtonStyle())
            Button(L("Block this key")) {
                Task { await block(envelope.from) }
            }
            .buttonStyle(KenniSecondaryButtonStyle(foreground: .kenniCoral))
        }
    }

    private func done(saidYes: Bool) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: saidYes ? "checkmark.seal.fill" : "exclamationmark.octagon.fill")
                .font(.system(size: 80, weight: .semibold))
                .foregroundStyle(saidYes ? AnyShapeStyle(KenniGradient.cool)
                                         : AnyShapeStyle(Color.kenniCoral))
                .bounceOnAppear()
                .accessibilityHidden(true)
            Text(saidYes ? L("Confirmed — signed by your key")
                         : L("Alarm sent — they've been warned"))
                .font(.title3.bold())
                .multilineTextAlignment(.center)
            Spacer()
            Button(L("Done")) { dismiss() }
                .buttonStyle(KenniPrimaryButtonStyle())
        }
    }

    private func info(icon: String, title: String, text: String) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 64))
                .foregroundStyle(Color.kenniAmber)
                .accessibilityHidden(true)
            Text(title)
                .font(.title3.bold())
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button(L("Close")) { dismiss() }
                .buttonStyle(KenniSecondaryButtonStyle())
        }
    }

    private func load() async {
        guard let identity = identityStore.identity else {
            phase = .failed
            return
        }
        do {
            let envelope = try await IncomingRequests.load(requestID: requestID, identity: identity)
            let contact = contacts.first { $0.idKey == envelope.from }
            phase = .prompt(envelope, contact)
        } catch IncomingRequests.Failure.expired {
            phase = .expired
        } catch {
            phase = .failed
        }
    }

    private func answer(_ saidYes: Bool, envelope: VerifyRequestEnvelope) async {
        guard let identity = identityStore.identity, !isAnswering else { return }
        // Signing "it's me" in your name is exactly what the lock is for.
        guard await lock.authenticate(reason: L("Confirm that it is really you")) else {
            return
        }
        isAnswering = true
        defer { isAnswering = false }
        do {
            try await IncomingRequests.answer(envelope, confirmed: saidYes, identity: identity)
            phase = .answered(saidYes)
        } catch IncomingRequests.Failure.expired {
            phase = .expired
        } catch {
            phase = .failed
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
