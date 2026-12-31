import SwiftUI
import SwiftData

/// Outgoing live check: sign a question, relay it, and wait for the contact's
/// signed answer. The verdict is decided on THIS phone by checking the answer's
/// signature against the stored contact key.
struct CheckView: View {
    let contact: Contact
    let channel: ConversationChannel
    /// Called when the user is finished, to get back to the people.
    let onDone: () -> Void
    @Environment(IdentityStore.self) private var identityStore
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Phase: Equatable {
        case sending
        case waiting(secondsLeft: Int)
        case confirmed(at: Date, isBound: Bool)
        case denied
        case invalid
        case timeout
        case unreachable
        case busy
        case failed
    }

    @State private var phase: Phase = .sending
    @State private var request: VerifyRequestEnvelope?
    @State private var activity = CheckActivity()
    @State private var showCodes = false

    var body: some View {
        content
            .task { await run() }
            .onChange(of: router.answeredRequestID, initial: true) { _, id in
                // The answer push arrived: fetch it now instead of at the next poll.
                guard let id, id == request?.reqID else { return }
                router.answeredRequestID = nil
                Task { await fetchAnswer() }
            }
            .onDisappear {
                if case .waiting = phase { Task { await activity.cancel() } }
            }
            .sensoryFeedback(trigger: phase) { _, new in
                switch new {
                case .confirmed: .success
                case .denied, .invalid: .error
                case .timeout, .unreachable, .busy, .failed: .warning
                case .sending, .waiting: nil
                }
            }
            .fullScreenCover(isPresented: $showCodes, onDismiss: finish) {
                SpokenCodeView(contact: contact)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .sending, .waiting: waiting
        case .confirmed(let date, let isBound): confirmed(at: date, isBound: isBound)
        case .denied:
            AlarmView(contact: contact, title: channel.alarmTitle(contact.displayName),
                      message: channel.denial(from: contact.displayName),
                      firstStep: channel.firstStep, onDone: finish)
        case .invalid:
            AlarmView(contact: contact, title: channel.alarmTitle(contact.displayName),
                      message: L("The answer wasn't signed with %@'s key. Someone is interfering.",
                                 contact.displayName),
                      firstStep: channel.firstStep, onDone: finish)
        case .timeout:
            noResult(title: L("%@ didn't answer", contact.displayName),
                     text: L("That proves nothing either way. Agree to nothing, and call %@ on the number you know.",
                             contact.displayName))
        case .unreachable:
            noResult(title: L("%@ can't be reached", contact.displayName),
                     text: L("Either you're offline, or %@ has no KENNI running right now. A spoken code works without internet.",
                             contact.displayName))
        case .busy:
            noResult(title: L("Too many checks right now"),
                     text: L("Wait a minute and try again, or use a spoken code."))
        case .failed:
            noResult(title: L("That didn't work"),
                     text: L("The question couldn't be sent. Try again in a moment, or use a spoken code."))
        }
    }

    // MARK: Asking

    private var waiting: some View {
        FloodScreen(color: contact.color.base) {
            VStack(alignment: .leading, spacing: 12) {
                FittingSeal(size: 350) { size in
                    ZStack {
                        SealView(key: contact.idKey, size: size * 0.857, color: contact.color.line, line: 0.6,
                                 condition: contact.sealCondition)
                        Circle()
                            .stroke(.white.opacity(0.18), lineWidth: 6)
                            .padding(5)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(.white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(5)
                            .animation(reduceMotion ? nil : .linear(duration: 1), value: progress)
                    }
                }
                .padding(.bottom, 14)
                Text(L("Asking %@", contact.displayName)).kenniHeading(46)
                Text(L("Don't agree to anything yet. Your phone buzzes when the answer arrives.")).kenniBody(20)
                if case .waiting(let seconds) = phase {
                    Text(L("%d seconds left", seconds))
                        .font(.kenni(20, .heavy))
                        .monospacedDigit()
                        .padding(.top, 4)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                Spacer(minLength: 20)
                Button(L("Cancel")) { dismiss() }
                    .buttonStyle(.kenni(.outlined(.white)))
            }
        }
    }

    private var progress: Double {
        if case .waiting(let seconds) = phase { return Double(seconds) / VerifyRequestEnvelope.ttl }
        return 1
    }

    // MARK: Confirmed

    private func confirmed(at date: Date, isBound: Bool) -> some View {
        ConfirmedView(contact: contact, title: confirmedTitle(isBound: isBound), onDone: finish) {
            if isBound {
                TimelineView(.periodic(from: date, by: 1)) { context in
                    Text(channel.confirmation(from: contact.displayName,
                                              when: RelativeTime.text(from: date, to: context.date)))
                        .kenniBody(20)
                }
            } else {
                Text(L("%@ uses an older KENNI. Its answer doesn't say which conversation it is for, so also ask something only %@ knows.",
                       contact.displayName, contact.displayName))
                    .kenniBody(20)
            }
            if !contact.isSealComplete {
                Text(L("You've never met with KENNI, so this only proves it's whoever sent you %@'s link.",
                       contact.displayName))
                    .kenniBody(17)
            } else if isBound {
                Text(L("KENNI confirms the person, not the request. If it's about money or codes, still ask why."))
                    .kenniBody(17)
            } else {
                Text(L("Ask %@ to update KENNI. After that, answers count for one conversation only.",
                       contact.displayName))
                    .kenniBody(17)
            }
        }
    }

    private func confirmedTitle(isBound: Bool) -> String {
        contact.isSealComplete && isBound
            ? L("It's really %@", contact.displayName)
            : L("%@'s phone said yes", contact.displayName)
    }

    // MARK: No result

    private func noResult(title: String, text: String) -> some View {
        FillingScroll {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    CircleButton(icon: "xmark", label: L("Close"), action: finish)
                    Spacer()
                }
                NoResultSeal(contact: contact)
                Text(title).kenniHeading(40)
                Text(text).kenniNote(19)
                Spacer(minLength: 20)
                if contact.phoneNumber != nil {
                    CallButton(contact: contact, title: L("Call %@", contact.displayName),
                               style: .kenniPrimary)
                    Button(L("Use a spoken code")) { showCodes = true }.buttonStyle(.kenniSecondary)
                } else {
                    Button(L("Use a spoken code")) { showCodes = true }.buttonStyle(.kenniPrimary)
                }
                Button(L("Done"), action: finish).buttonStyle(.kenniText)
            }
        }
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
    }

    private func finish() {
        dismiss()
        onDone()
    }

    // MARK: Protocol

    private func run() async {
        guard request == nil, let identity = identityStore.identity else { return }
        let api = APIClient(identity: identity)
        let envelope: VerifyRequestEnvelope
        do {
            envelope = try VerifyRequestEnvelope.make(identity: identity, to: contact.idKey,
                                                      channel: channel)
            let secret = try? contact.pairwiseSecret(with: identity)
            let deadline = Date(timeIntervalSince1970: envelope.ts + VerifyRequestEnvelope.ttl)
            let activityToken = await activity.start(for: contact, channel: channel,
                                                     deadline: deadline)
            try await api.sendVerifyRequest(
                envelope,
                contactToken: secret.map { ContactToken.token(secret: $0, recipient: contact.idKey) },
                activityToken: activityToken)
        } catch let error as APIError {
            switch error.statusCode {
            case 404: phase = .unreachable
            case 429: phase = .busy
            default: phase = .failed
            }
            await activity.cancel()
            return
        } catch {
            phase = .unreachable
            await activity.cancel()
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
            // Fallback; the answer push normally arrives first.
            if Date().timeIntervalSince(lastPoll) >= 3 {
                lastPoll = Date()
                await fetchAnswer()
            }
        }
        // One last look: the answer may have come in during the final seconds.
        await fetchAnswer()
        settle(.timeout, isBound: false)
    }

    private func fetchAnswer() async {
        guard case .waiting = phase, let request, let identity = identityStore.identity,
              let status = try? await APIClient(identity: identity).status(reqID: request.reqID),
              let payload = status.responsePayload else { return }
        guard let answer = VerifyAnswerEnvelope(payloadString: payload) else {
            settle(.invalid, isBound: false)
            return
        }
        let check = answer.check(request: request, responderKey: contact.idKey,
                                 knowsNewFormat: contact.knowsNewFormat)
        if check == .bound { ContactBook.markNewFormat(contact, in: modelContext) }
        settle(check == .invalid ? .invalid : answer.answer ? .passed : .denied,
               isBound: check == .bound)
    }

    private func settle(_ outcome: VerificationOutcome, isBound: Bool) {
        guard case .waiting = phase else { return }
        VerificationLog.record(.call, outcome: outcome, contact: contact, in: modelContext,
                               identity: identityStore.identity)
        let activityPhase: String
        switch outcome {
        case .passed:
            phase = .confirmed(at: .now, isBound: isBound)
            activityPhase = contact.isSealComplete && isBound ? "verified" : "answeredYes"
        case .denied: (phase, activityPhase) = (.denied, "denied")
        case .invalid, .failed: (phase, activityPhase) = (.invalid, "invalid")
        case .timeout: (phase, activityPhase) = (.timeout, "expired")
        }
        Task { await activity.finish(phase: activityPhase) }
    }
}

/// The person's colour across the screen, with a check mark in their seal.
struct ConfirmedView<Details: View>: View {
    let contact: Contact
    let title: String
    let onDone: () -> Void
    @ViewBuilder var details: Details
    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        FloodScreen(color: contact.color.base) {
            VStack(alignment: .leading, spacing: 14) {
                FittingSeal(size: 340) { size in
                    ZStack {
                        SealView(key: contact.idKey, size: size, color: .white, line: 0.75,
                                 condition: contact.sealCondition)
                            .rotationEffect(.degrees(isShown || reduceMotion ? 0 : -50))
                        Image(systemName: "checkmark")
                            .font(.system(size: size * 0.153, weight: .bold))
                            .foregroundStyle(contact.color.base)
                            .frame(width: size * 0.33, height: size * 0.33)
                            .background(.white, in: Circle())
                            .scaleEffect(isShown || reduceMotion ? 1 : 0.2)
                    }
                }
                Text(title).kenniHeading(48)
                details
                Spacer(minLength: 20)
                Button(L("Done"), action: onDone)
                    .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
            }
        }
        .onAppear { withAnimation(.spring(duration: 0.7, bounce: 0.3)) { isShown = true } }
    }
}

/// Neither yes nor no: just the rim, in the person's colour.
struct NoResultSeal: View {
    let contact: Contact
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        SealView(key: contact.idKey, size: 200, color: contact.color.tint(scheme), line: 0.8,
                 condition: .unfinished)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
    }
}
