import SwiftUI
import SwiftData

/// A business says it is contacting us right now. Shows who (as approved by
/// KENNI) and lets the customer confirm or flag it.
struct OutboundVerificationView: View {
    let verificationID: UUID
    @Environment(IdentityStore.self) private var identityStore
    @Environment(AppLockManager.self) private var lock
    @Environment(\.dismiss) private var dismiss

    enum Phase {
        case loading
        case ready(APIClient.OutboundVerification)
        case answered(Bool, APIClient.OutboundVerification)
        case expired
        case failed
    }

    @State private var phase: Phase = .loading

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    switch phase {
                    case .loading:
                        ProgressView().padding(.top, 80)
                    case .ready(let verification):
                        ready(verification)
                    case .answered(let confirmed, let verification):
                        answered(confirmed, verification)
                    case .expired:
                        message(icon: "clock.badge.xmark", title: L("This confirmation expired"),
                                text: L("Ask the business to send it again while you're talking."))
                    case .failed:
                        message(icon: "exclamationmark.triangle.fill",
                                title: L("Couldn't load the confirmation"),
                                text: L("Check your connection and try again from the notification."))
                    }
                }
                .padding(24)
            }
            .background(Color.kenniBackground)
            .navigationTitle(L("Who is contacting you?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(L("Close")) { dismiss() } }
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private func ready(_ verification: APIClient.OutboundVerification) -> some View {
        BusinessLogo(business: verification.business).padding(.top, 12)
        Label(L("Approved by KENNI"), systemImage: "checkmark.seal.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(KenniGradient.cool)
        Text(verification.business.name)
            .font(.largeTitle.bold())
            .multilineTextAlignment(.center)
        Text(L("%@ says they are contacting you right now.", verification.representative.displayName))
            .font(.title3)
            .multilineTextAlignment(.center)
        Text(verification.business.address)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        Text(L("Are you talking to them right now?"))
            .font(.headline)
            .padding(.top, 8)
        Button {
            Task { await answer(true, verification) }
        } label: {
            Label(L("Yes, we're in contact"), systemImage: "checkmark.circle.fill")
        }
        .buttonStyle(KenniPrimaryButtonStyle(fill: .kenniCyan))
        Button {
            Task { await answer(false, verification) }
        } label: {
            Label(L("I don't know this"), systemImage: "xmark.octagon.fill")
        }
        .buttonStyle(KenniSecondaryButtonStyle(foreground: .kenniCoral))
    }

    @ViewBuilder
    private func answered(_ confirmed: Bool, _ verification: APIClient.OutboundVerification) -> some View {
        Image(systemName: confirmed ? "checkmark.seal.fill" : "hand.raised.fill")
            .font(.system(size: 80, weight: .semibold))
            .foregroundStyle(confirmed ? AnyShapeStyle(KenniGradient.cool) : AnyShapeStyle(Color.kenniAmber))
            .padding(.top, 60)
            .accessibilityHidden(true)
        Text(confirmed
             ? L("It's really %@", verification.business.name)
             : L("%@ was told you don't know this.", verification.business.name))
            .font(.title2.bold())
            .multilineTextAlignment(.center)
        Text(confirmed
             ? L("The confirmation came from a device KENNI approved for this business.")
             : L("If someone on the phone claims to be from this business, hang up and call the number on their official website."))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        Button(L("Done")) { dismiss() }
            .buttonStyle(KenniPrimaryButtonStyle())
            .padding(.top, 20)
    }

    private func message(icon: String, title: String, text: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 64))
                .foregroundStyle(Color.kenniAmber)
                .padding(.top, 60)
                .accessibilityHidden(true)
            Text(title).font(.title3.bold()).multilineTextAlignment(.center)
            Text(text).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    private func load() async {
        guard let identity = identityStore.identity else { phase = .failed; return }
        do {
            let verification = try await APIClient(identity: identity)
                .outboundVerification(id: verificationID)
            phase = verification.status == "pending" ? .ready(verification) : .expired
        } catch {
            phase = .failed
        }
    }

    private func answer(_ confirmed: Bool, _ verification: APIClient.OutboundVerification) async {
        guard let identity = identityStore.identity,
              await lock.authenticate(reason: L("Confirm that it is really you")) else { return }
        do {
            try await APIClient(identity: identity).answerOutbound(id: verificationID,
                                                                   confirmed: confirmed)
            phase = .answered(confirmed, verification)
        } catch APIError.http(410, _) {
            phase = .expired
        } catch {
            phase = .failed
        }
    }
}

/// A family member's check failed — someone may be impersonating one of their
/// contacts, and they might be on the phone with them right now.
struct FamilyAlertView: View {
    let alertID: UUID
    @Environment(IdentityStore.self) private var identityStore
    @Environment(\.dismiss) private var dismiss
    @Query private var contacts: [Contact]

    enum Phase {
        case loading
        case ready(sender: Contact, message: FamilyAlerts.Message)
        case unreadable
    }

    @State private var phase: Phase = .loading

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.kenniBackground)
            case .ready(let sender, let message):
                ScamAlertView(
                    title: L("A KENNI check on %@'s phone just failed.", sender.displayName),
                    message: message.outcome == VerificationOutcome.denied.rawValue
                        ? L("“%@” said it wasn't them. Someone may be pretending to be %@ and talking to %@ right now. Call %@ on a number you know.",
                            message.subject, message.subject, sender.displayName, sender.displayName)
                        : L("The check of “%@” didn't pass. Call %@ on a number you know and make sure they're OK.",
                            message.subject, sender.displayName)
                ) { dismiss() }
            case .unreadable:
                VStack(spacing: 16) {
                    Text(L("A family alert arrived, but it couldn't be read."))
                        .font(.headline)
                        .multilineTextAlignment(.center)
                    Button(L("Close")) { dismiss() }
                        .buttonStyle(KenniSecondaryButtonStyle())
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.kenniBackground)
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard let identity = identityStore.identity,
              let alert = try? await APIClient(identity: identity).familyAlert(id: alertID),
              let senderKey = Data(base64URLEncoded: alert.from),
              let sender = contacts.first(where: { $0.idKey == senderKey }),
              let message = FamilyAlerts.open(alert, from: sender, identity: identity) else {
            phase = .unreadable
            return
        }
        phase = .ready(sender: sender, message: message)
    }
}
