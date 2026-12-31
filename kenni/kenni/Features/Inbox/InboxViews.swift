import SwiftUI
import SwiftData

/// A company says it is contacting us right now. Shows who (as approved by
/// KENNI) and lets the customer confirm or flag it.
struct OutboundVerificationView: View {
    let verificationID: UUID
    let onClose: () -> Void
    @Environment(IdentityStore.self) private var identityStore
    @Environment(AppLockManager.self) private var lock

    enum Phase {
        case loading
        case ready(APIClient.OutboundVerification)
        case answered(Bool, APIClient.OutboundVerification)
        case expired
        case failed
    }

    @State private var phase: Phase = .loading
    @State private var isAnswering = false

    var body: some View {
        InkScreen {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    CircleButton(icon: "xmark", label: L("Close"), fill: .white,
                                 foreground: .kenniInkFixed, action: onClose)
                    Spacer()
                }
                switch phase {
                case .loading:
                    ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 120)
                    Spacer()
                case .ready(let verification):
                    ready(verification)
                case .answered(let confirmed, let verification):
                    answered(confirmed, verification)
                case .expired:
                    message(title: L("This confirmation expired"),
                            text: L("Ask the company to send it again while you're talking."))
                case .failed:
                    message(title: L("Couldn't load the confirmation"),
                            text: L("Check your connection and try again from the notification."))
                }
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private func ready(_ verification: APIClient.OutboundVerification) -> some View {
        BusinessLogo(business: verification.business).padding(.top, 12)
        Text(L("%@ says they're contacting you now", verification.business.name)).kenniHeading(42)
        VStack(spacing: 0) {
            InkFact(L("Who"), verification.representative.displayName)
            InkFact(L("Address"), verification.business.address)
        }
        Text(L("Are you talking to them right now?")).kenniBody(20)
        Spacer(minLength: 20)
        Button(L("Yes, we're in contact")) { answer(true, verification) }
            .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed), height: 66, fontSize: 21))
            .disabled(isAnswering)
        Button(L("No, I'm not")) { answer(false, verification) }
            .buttonStyle(.kenni(.outlined(.white), height: 66, fontSize: 21))
            .disabled(isAnswering)
    }

    @ViewBuilder
    private func answered(_ confirmed: Bool, _ verification: APIClient.OutboundVerification) -> some View {
        BusinessLogo(business: verification.business).padding(.top, 12)
        Text(confirmed
             ? L("This is really %@", verification.business.name)
             : L("Hang up. %@ knows it wasn't you.", verification.business.name))
            .kenniHeading(46)
        Text(confirmed
             ? L("The confirmation came from a device KENNI approved for this company.")
             : L("If someone claims to be from this company, end the call and dial the number on their official website."))
            .kenniBody(20)
        Spacer(minLength: 20)
        if confirmed {
            Text(L("A real bank never asks for your password or card PIN."))
                .kenniBody(18)
                .foregroundStyle(InkFact.quiet)
        }
        Button(L("Done"), action: onClose)
            .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
    }

    @ViewBuilder
    private func message(title: String, text: String) -> some View {
        Text(title).kenniHeading(42).padding(.top, 24)
        Text(text).kenniBody(20)
        Spacer(minLength: 20)
        Button(L("Done"), action: onClose)
            .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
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

    private func answer(_ confirmed: Bool, _ verification: APIClient.OutboundVerification) {
        guard let identity = identityStore.identity, !isAnswering else { return }
        isAnswering = true
        Task {
            defer { isAnswering = false }
            guard await lock.authenticate(reason: L("Confirm that it is really you")) else { return }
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
}

/// A family member's check failed, or they asked for help. They might be on the
/// phone with someone right now.
struct FamilyAlertView: View {
    let alertID: UUID
    let onClose: () -> Void
    @Environment(IdentityStore.self) private var identityStore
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
                    .tint(.kenniInk)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.kenniGround.ignoresSafeArea())
            case .ready(let sender, let message) where message.outcome == FamilyAlerts.helpOutcome:
                help(for: sender, sentAt: message.at)
            case .ready(let sender, let message):
                alarm(from: sender, message)
            case .unreadable:
                FillingScroll {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(L("A family alert couldn't be read")).kenniHeading(40).padding(.top, 40)
                        Text(L("It may be from someone who isn't in your KENNI, or it is older than a day.")).kenniNote(19)
                        Spacer(minLength: 20)
                        Button(L("Done"), action: onClose).buttonStyle(.kenniPrimary)
                    }
                }
                .background(Color.kenniGround.ignoresSafeArea())
                .foregroundStyle(Color.kenniInk)
            }
        }
        .task { await load() }
    }

    /// "I'm unsure." Their colour, not red: nothing has gone wrong yet.
    private func help(for sender: Contact, sentAt: Double) -> some View {
        FloodScreen(color: sender.color.base) {
            VStack(alignment: .leading, spacing: 14) {
                FittingSeal(size: 260) {
                    SealView(key: sender.idKey, size: $0, color: sender.color.line, line: 0.7,
                             condition: sender.sealCondition)
                }
                Text(L("%@ needs your help", sender.displayName)).kenniHeading(46)
                Text(L("Someone is contacting %@, and they aren't sure who it is. Call them now.", sender.displayName))
                    .kenniBody(20)
                sentLine(sentAt)
                Spacer(minLength: 20)
                CallButton(contact: sender, title: L("Call %@", sender.displayName),
                           style: .kenni(.filled(.white, text: .kenniInkFixed)))
                Button(L("Done"), action: onClose).buttonStyle(.kenni(.outlined(.white)))
            }
        }
    }

    private func alarm(from sender: Contact, _ message: FamilyAlerts.Message) -> some View {
        FloodScreen(color: PersonColor.danger.base) {
            VStack(alignment: .leading, spacing: 14) {
                FittingSeal(size: 226) {
                    SealView(key: sender.idKey, size: $0, color: PersonColor.danger.line, line: 0.9,
                             condition: .broken)
                }
                .padding(.bottom, 6)
                Text(L("%@ may be talking to a scammer", sender.displayName)).kenniHeading(44)
                Text(message.outcome == VerificationOutcome.denied.rawValue
                     ? L("Someone contacted %@ as “%@”. The real one just said it isn't them.",
                         sender.displayName, message.subject)
                     : L("%@ checked “%@”, and the check failed.", sender.displayName, message.subject))
                    .kenniBody(20)
                sentLine(message.at)
                Spacer(minLength: 20)
                CallButton(contact: sender, title: L("Call %@ now", sender.displayName),
                           style: .kenni(.filled(.white, text: PersonColor.danger.base)))
                Button(L("Done"), action: onClose).buttonStyle(.kenni(.outlined(.white)))
            }
        }
    }

    private func sentLine(_ timestamp: Double) -> some View {
        Text(L("Sent %@", RelativeTime.text(from: Date(timeIntervalSince1970: timestamp), to: .now)))
            .font(.kenni(18, .semibold))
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
