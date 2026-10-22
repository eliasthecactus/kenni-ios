import SwiftUI
import SwiftData

/// Outgoing live check: sign a request, relay it, and wait for the contact's
/// signed answer. The verdict is decided on THIS phone by checking the answer
/// signature against the stored contact key.
struct VerifyCallView: View {
    @Bindable var contact: Contact
    @Environment(IdentityStore.self) private var identityStore
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    enum Phase: Equatable {
        case sending
        case waiting(secondsLeft: Int)
        case verified
        case denied
        case invalid
        case timeout
        case unreachable
        case busy
        case failed(String)
    }

    /// Poll fallback; the answer push normally arrives first.
    private static let pollInterval: Duration = .seconds(3)

    @State private var phase: Phase = .sending
    @State private var request: VerifyRequestEnvelope?
    @State private var activity = CheckActivity()

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                switch phase {
                case .sending, .waiting:
                    waiting
                case .verified:
                    verifiedResult
                case .denied, .invalid:
                    // Shown by the scam alert cover.
                    Spacer()
                case .timeout:
                    result(icon: "clock.badge.questionmark", style: AnyShapeStyle(Color.kenniAmber),
                           title: L("No answer"),
                           text: L("No reply within 90 seconds. Try the offline codes, or reach them on a channel you already trust."))
                case .unreachable:
                    result(icon: "wifi.slash", style: AnyShapeStyle(Color.kenniAmber),
                           title: L("%@ can't be reached", contact.displayName),
                           text: L("They haven't enabled notifications yet, or you are offline. The offline codes always work."))
                case .busy:
                    result(icon: "hourglass", style: AnyShapeStyle(Color.kenniAmber),
                           title: L("Too many checks right now"),
                           text: L("Wait a minute and try again, or use the offline codes."))
                case .failed(let message):
                    result(icon: "exclamationmark.triangle.fill", style: AnyShapeStyle(Color.kenniAmber),
                           title: L("Something went wrong"), text: message)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.kenniBackground)
            .navigationTitle(L("Live check"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("Done")) { dismiss() }
                }
            }
        }
        .fullScreenCover(isPresented: Binding(get: { phase == .denied || phase == .invalid },
                                              set: { if !$0 { dismiss() } })) {
            ScamAlertView(
                title: phase == .denied
                    ? L("%@ says: that's NOT them!", contact.displayName)
                    : L("The reply wasn't signed with %@'s key.", contact.displayName),
                message: L("Someone may be pretending to be %@.", contact.displayName)
            ) { dismiss() }
        }
        .task { await run() }
        .onChange(of: router.answeredRequestID) { _, id in
            // The answer push arrived: fetch it now instead of at the next poll.
            guard let id, id == request?.reqID else { return }
            router.answeredRequestID = nil
            Task { await fetchAnswer() }
        }
        .onDisappear {
            if case .waiting = phase { Task { await activity.finish(phase: "expired") } }
        }
    }

    private var waiting: some View {
        VStack(spacing: 20) {
            Spacer()
            ZStack {
                Circle()
                    .stroke(Color.kenniCard, lineWidth: 6)
                    .frame(width: 120, height: 120)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(KenniGradient.brand, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .frame(width: 120, height: 120)
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: progress)
                Image(systemName: "person.fill.questionmark")
                    .font(.system(size: 40))
                    .foregroundStyle(KenniGradient.brand)
            }
            .accessibilityHidden(true)
            Text(L("Asking %@ to confirm it's really them…", contact.displayName))
                .font(.headline)
                .multilineTextAlignment(.center)
            if case .waiting(let seconds) = phase {
                Text(L("%d s", seconds))
                    .font(.system(.title3, design: .monospaced, weight: .bold))
                    .foregroundStyle(.secondary)
                Text(L("You can go back to your call — the result shows on the lock screen."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Spacer()
            Button(L("Cancel")) { dismiss() }
                .buttonStyle(KenniSecondaryButtonStyle())
        }
    }

    private var progress: Double {
        if case .waiting(let seconds) = phase {
            return Double(seconds) / VerifyRequestEnvelope.ttl
        }
        return 1
    }

    @ViewBuilder
    private var verifiedResult: some View {
        if contact.trustLevel == .verified {
            result(icon: "checkmark.seal.fill", style: AnyShapeStyle(KenniGradient.cool),
                   title: L("It's really %@", contact.displayName),
                   text: L("Their device signed the confirmation seconds ago. You can trust this conversation."))
        } else {
            // Only as strong as the original exchange: for a contact added by
            // link, this proves you're talking to whoever sent that link.
            result(icon: "checkmark.circle.fill", style: AnyShapeStyle(KenniGradient.cool),
                   title: L("Confirmed by %@'s phone", contact.displayName),
                   text: L("The phone you added as %@ signed this seconds ago. You never verified this contact in person, so this is only as trustworthy as the way you got their code.", contact.displayName))
        }
    }

    private func result(icon: String, style: AnyShapeStyle, title: String, text: String) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 80, weight: .semibold))
                .foregroundStyle(style)
                .bounceOnAppear()
                .accessibilityHidden(true)
            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(text)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button(L("Done")) { dismiss() }
                .buttonStyle(KenniPrimaryButtonStyle())
        }
    }

    private func run() async {
        guard let identity = identityStore.identity else { return }
        let api = APIClient(identity: identity)
        let envelope: VerifyRequestEnvelope
        do {
            envelope = try VerifyRequestEnvelope.make(identity: identity, to: contact.idKey)
            let deadline = Date(timeIntervalSince1970: envelope.ts + VerifyRequestEnvelope.ttl)
            let activityToken = await activity.start(contactName: contact.displayName,
                                                     deadline: deadline)
            try await api.sendVerifyRequest(envelope, activityToken: activityToken)
        } catch let error as APIError {
            switch error.statusCode {
            case 404: phase = .unreachable
            case 429: phase = .busy
            default: phase = .failed(L("The check couldn't be sent. Try again in a moment."))
            }
            await activity.finish(phase: "expired")
            return
        } catch {
            phase = .unreachable
            await activity.finish(phase: "expired")
            return
        }
        request = envelope

        let deadline = Date(timeIntervalSince1970: envelope.ts + VerifyRequestEnvelope.ttl)
        phase = .waiting(secondsLeft: Int(VerifyRequestEnvelope.ttl))
        var lastPoll = Date.distantPast
        while Date() < deadline {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
            guard case .waiting = phase else { return }
            phase = .waiting(secondsLeft: max(0, Int(deadline.timeIntervalSinceNow)))
            if Date().timeIntervalSince(lastPoll) >= 3 {
                lastPoll = Date()
                await fetchAnswer()
            }
        }
        guard case .waiting = phase else { return }
        settle(.timeout)
    }

    private func fetchAnswer() async {
        guard case .waiting = phase, let request, let identity = identityStore.identity,
              let status = try? await APIClient(identity: identity).status(reqID: request.reqID),
              let payload = status.responsePayload else { return }
        guard let answer = VerifyAnswerEnvelope(payloadString: payload),
              answer.isValid(request: request, responderKey: contact.idKey) else {
            settle(.invalid)
            return
        }
        settle(answer.answer ? .passed : .denied)
    }

    private func settle(_ outcome: VerificationOutcome) {
        guard case .waiting = phase else { return }
        VerificationLog.record(.call, outcome: outcome, contact: contact, in: modelContext,
                               identity: identityStore.identity)
        switch outcome {
        case .passed: phase = .verified
        case .denied: phase = .denied
        case .invalid, .failed: phase = .invalid
        case .timeout: phase = .timeout
        }
        let activityPhase = switch outcome {
        case .passed: "verified"
        case .denied: "denied"
        case .invalid, .failed: "invalid"
        case .timeout: "expired"
        }
        Task { await activity.finish(phase: activityPhase) }
    }
}
