import Foundation
import CryptoKit

/// Loading and answering a live check addressed to us — shared by the incoming
/// screen and the notification actions.
enum IncomingRequests {
    enum Failure: Error {
        case expired
        case invalid
    }

    /// Fetches the request and checks it is really addressed to us and signed
    /// by its sender. Whether the sender is a contact is up to the caller.
    static func load(requestID: String, identity: KenniIdentity) async throws -> VerifyRequestEnvelope {
        let status = try await APIClient(identity: identity).status(reqID: requestID)
        guard status.status != "expired" else { throw Failure.expired }
        guard let envelope = VerifyRequestEnvelope(payloadString: status.requestPayload),
              envelope.reqID == requestID,
              envelope.to == identity.signingKey.publicKey.rawRepresentation,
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
            throw Failure.expired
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

    /// Outcomes worth waking someone up for. Timeouts happen too often to alarm anyone.
    static func shouldAlert(_ outcome: VerificationOutcome) -> Bool {
        outcome == .denied || outcome == .invalid || outcome == .failed
    }

    static func send(about subject: Contact, outcome: VerificationOutcome,
                     helpers: [Contact], identity: KenniIdentity) async {
        guard shouldAlert(outcome) else { return }
        let message = Message(subject: subject.displayName, outcome: outcome.rawValue,
                              at: Date().timeIntervalSince1970)
        guard let plaintext = try? JSONEncoder().encode(message) else { return }
        let api = APIClient(identity: identity)
        for helper in helpers where helper.idKey != subject.idKey {
            guard let secret = try? helper.pairwiseSecret(with: identity),
                  let sealed = try? PairwiseBox.seal(plaintext, secret: secret, context: context)
            else { continue }
            try? await api.sendFamilyAlert(id: UUID(), to: helper.idKey, payload: sealed)
        }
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
