import Foundation
import CryptoKit

/// Loading and answering a live check addressed to us — shared by the incoming
/// screen and the notification actions.
enum IncomingRequests {
    enum Failure: Error {
        case expired
        /// Already answered, for example on your other phone.
        case answered
        case invalid
    }

    /// Fetches the request and checks it is really addressed to us and signed
    /// by its sender. Whether the sender is a contact is up to the caller.
    static func load(requestID: String, identity: KenniIdentity) async throws -> VerifyRequestEnvelope {
        let status = try await APIClient(identity: identity).status(reqID: requestID)
        guard status.status != "expired" else { throw Failure.expired }
        guard status.status != "answered" else { throw Failure.answered }
        guard let envelope = VerifyRequestEnvelope(payloadString: status.requestPayload),
              envelope.reqID == requestID,
              envelope.to == identity.publicKey,
              envelope.isValid(expectedFrom: nil) else {
            throw Failure.invalid
        }
        return envelope
    }

    static func answer(_ envelope: VerifyRequestEnvelope, confirmed: Bool,
                       identity: KenniIdentity) async throws {
        let answer = try VerifyAnswerEnvelope.make(request: envelope, answer: confirmed,
                                                   identity: identity)
        do {
            try await APIClient(identity: identity).respond(reqID: envelope.reqID,
                                                            payload: answer.payloadString)
        } catch APIError.http(410, _) {
            // Too late, or another phone was faster. The relay says 410 for both.
            let status = try? await APIClient(identity: identity).status(reqID: envelope.reqID)
            throw status?.status == "answered" ? Failure.answered : Failure.expired
        }
    }
}

/// "A check for one of our contacts just failed" — sent to the contacts you
/// marked as family helpers. Encrypted with the pairwise key, so only they can
/// read whom it is about.
enum FamilyAlerts {
    private static let context = "kenni/v1/family-alert"

    struct Message: Codable {
        /// The contact the failed check was about, as the sender knows them.
        let subject: String
        let outcome: String
        let at: Double
    }

    /// Sent when someone taps "I'm unsure, ask … to help". Not the result of a
    /// check, so it isn't a `VerificationOutcome`.
    static let helpOutcome = "help"

    /// Outcomes worth waking someone up for. Timeouts happen too often to alarm anyone.
    static func shouldAlert(_ outcome: VerificationOutcome) -> Bool {
        outcome == .denied || outcome == .invalid || outcome == .failed
    }

    /// Returns how many of them were reached.
    @discardableResult
    static func send(about subject: Contact, outcome: VerificationOutcome,
                     to helpers: [Contact], identity: KenniIdentity) async -> Int {
        guard shouldAlert(outcome) else { return 0 }
        return await send(Message(subject: subject.displayName, outcome: outcome.rawValue,
                           at: Date().timeIntervalSince1970),
                   to: helpers.filter { $0.idKey != subject.idKey }, identity: identity)
    }

    /// "I'm not sure about someone, please call me." `subject` is what KENNI 1.0
    /// shows as the name of the failed check. True when it reached someone.
    @discardableResult
    static func askForHelp(from helper: Contact, identity: KenniIdentity) async -> Bool {
        await send(Message(subject: L("someone unknown"), outcome: helpOutcome,
                           at: Date().timeIntervalSince1970),
                   to: [helper], identity: identity) > 0
    }

    @discardableResult
    private static func send(_ message: Message, to recipients: [Contact],
                             identity: KenniIdentity) async -> Int {
        guard let plaintext = try? JSONEncoder().encode(message) else { return 0 }
        let api = APIClient(identity: identity)
        var reached = 0
        for recipient in recipients {
            guard let secret = try? recipient.pairwiseSecret(with: identity),
                  let sealed = try? PairwiseBox.seal(plaintext, secret: secret, context: context)
            else { continue }
            let token = ContactToken.token(secret: secret, recipient: recipient.idKey)
            if (try? await api.sendFamilyAlert(id: UUID(), to: recipient.idKey, payload: sealed,
                                               contactToken: token)) != nil {
                reached += 1
            }
        }
        return reached
    }

    /// Opens an alert from a known contact; nil when it can't be read.
    static func open(_ alert: APIClient.FamilyAlert, from sender: Contact,
                     identity: KenniIdentity) -> Message? {
        guard let secret = try? sender.pairwiseSecret(with: identity),
              let plaintext = try? PairwiseBox.open(alert.payload, secret: secret, context: context)
        else { return nil }
        return try? JSONDecoder().decode(Message.self, from: plaintext)
    }
}
