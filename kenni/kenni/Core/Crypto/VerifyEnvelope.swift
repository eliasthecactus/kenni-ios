import Foundation
import CryptoKit

/// How the two people are in contact while one checks the other. Part of what
/// gets signed, so an answer only counts for this kind of conversation.
enum ConversationChannel: String, CaseIterable, Codable {
    case phone
    case message
    case video
}

/// A signed call-verification request. The server relays it blindly; the target
/// phone validates the signature against the *stored* contact key.
///
/// Version 2 adds how the two are in contact (`ch`) and a second signature over
/// all of it (`sig2`). The version 1 signature stays, so KENNI 1.0 can still
/// read and answer it.
struct VerifyRequestEnvelope: Codable {
    private static let context = "kenni/v1/verify-req"
    private static let boundContext = "kenni/v2/verify-req"
    static let ttl: TimeInterval = 90
    /// Phones' clocks drift; the relay enforces the real 90 s expiry with its own
    /// clock, so the signed timestamp only needs to be roughly right.
    static let clockSkew: TimeInterval = 300

    let reqID: String
    let nonce: Data   // 32 bytes, single use
    let from: Data    // requester Ed25519 public key
    let to: Data      // target Ed25519 public key
    let ts: Double    // unix seconds
    let sig: Data
    var v: Int?
    var ch: String?
    var sig2: Data?

    static func make(identity: KenniIdentity, to: Data,
                     channel: ConversationChannel) throws -> VerifyRequestEnvelope {
        let reqID = UUID().uuidString
        let nonce = try SecureRandom.bytes(32)
        let from = identity.publicKey
        let ts = Date().timeIntervalSince1970
        guard let v1 = message(reqID: reqID, nonce: nonce, from: from, to: to, ts: ts),
              let v2 = boundMessage(reqID: reqID, nonce: nonce, from: from, to: to, ts: ts,
                                    channel: channel.rawValue) else { throw BundleError.malformed }
        return VerifyRequestEnvelope(
            reqID: reqID, nonce: nonce, from: from, to: to, ts: ts,
            sig: try identity.signingKey.signature(for: v1),
            v: 2, ch: channel.rawValue, sig2: try identity.signingKey.signature(for: v2))
    }

    /// True for a version 2 request. Only meaningful once `isValid` passed.
    var isBound: Bool { v != nil || ch != nil || sig2 != nil }

    /// Nil for version 1 requests and for kinds of contact this version doesn't know.
    var channel: ConversationChannel? { ch.flatMap(ConversationChannel.init) }

    /// `expectedFrom` is the stored key of the contact this claims to come from.
    func isValid(expectedFrom: Data?) -> Bool {
        if let expectedFrom, from != expectedFrom { return false }
        guard nonce.count == 32,
              abs(Date().timeIntervalSince1970 - ts) <= Self.clockSkew,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: from),
              let message = Self.message(reqID: reqID, nonce: nonce, from: from, to: to, ts: ts),
              key.isValidSignature(sig, for: message) else {
            return false
        }
        guard isBound else { return true }
        // Any trace of version 2 means all of it has to be there and correct.
        guard v == 2, let sig2, let signed = signedQuestion else { return false }
        return key.isValidSignature(sig2, for: signed)
    }

    /// The whole question as bytes: who asks whom, how they are in contact, when.
    /// The answer signs exactly this.
    var signedQuestion: Data? {
        guard let ch else { return nil }
        return Self.boundMessage(reqID: reqID, nonce: nonce, from: from, to: to, ts: ts, channel: ch)
    }

    var payloadString: String {
        (try? JSONEncoder().encode(self))?.base64URLEncodedString() ?? ""
    }

    init?(payloadString: String) {
        guard let data = Data(base64URLEncoded: payloadString),
              let envelope = try? JSONDecoder().decode(VerifyRequestEnvelope.self, from: data) else {
            return nil
        }
        self = envelope
    }

    init(reqID: String, nonce: Data, from: Data, to: Data, ts: Double, sig: Data,
         v: Int? = nil, ch: String? = nil, sig2: Data? = nil) {
        self.reqID = reqID
        self.nonce = nonce
        self.from = from
        self.to = to
        self.ts = ts
        self.sig = sig
        self.v = v
        self.ch = ch
        self.sig2 = sig2
    }

    private static func message(reqID: String, nonce: Data, from: Data, to: Data, ts: Double) -> Data? {
        guard let seconds = SignedMessage.seconds(ts) else { return nil }
        return Data(context.utf8) + Data(reqID.utf8) + nonce + from + to + seconds
    }

    private static func boundMessage(reqID: String, nonce: Data, from: Data, to: Data, ts: Double,
                                     channel: String) -> Data? {
        guard let seconds = SignedMessage.seconds(ts) else { return nil }
        return SignedMessage.build(boundContext, [
            from, to, Data(reqID.utf8), nonce, Data(channel.utf8), seconds,
        ])
    }
}

/// What a signed answer is worth on the phone that asked.
enum AnswerCheck: Equatable {
    /// Signed for this question, this asker and this kind of contact.
    case bound
    /// Signed by KENNI 1.0: the right key answered this request, but the answer
    /// doesn't say who asked or about which conversation.
    case unbound
    case invalid
}

/// The signed answer: "yes, that's me" or "no, someone's pretending".
///
/// Version 2 signs the whole question together with the answer. Version 1 only
/// signed the request's number and nonce, so it wasn't tied to who asked.
struct VerifyAnswerEnvelope: Codable {
    private static let context = "kenni/v1/verify-ans"
    private static let boundContext = "kenni/v2/verify-ans"

    let reqID: String
    let nonce: Data   // echoed from the request — binds the answer to it
    let answer: Bool
    let ts: Double
    let sig: Data
    var v: Int?

    /// Answers in the version the question was asked in.
    static func make(request: VerifyRequestEnvelope, answer: Bool,
                     identity: KenniIdentity) throws -> VerifyAnswerEnvelope {
        let ts = Date().timeIntervalSince1970
        let message = request.isBound
            ? boundMessage(request: request, answer: answer, ts: ts)
            : message(reqID: request.reqID, nonce: request.nonce, answer: answer, ts: ts)
        guard let message else { throw BundleError.malformed }
        return VerifyAnswerEnvelope(reqID: request.reqID, nonce: request.nonce, answer: answer,
                                    ts: ts, sig: try identity.signingKey.signature(for: message),
                                    v: request.isBound ? 2 : nil)
    }

    /// Checks the answer against the contact's stored key and *this* request.
    /// `knowsNewFormat`: this contact has used version 2 before, so an answer in
    /// the old format can only mean someone is trying to force it.
    func check(request: VerifyRequestEnvelope, responderKey: Data,
               knowsNewFormat: Bool) -> AnswerCheck {
        guard reqID == request.reqID, nonce == request.nonce, request.to == responderKey,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: responderKey) else {
            return .invalid
        }
        switch v {
        case 2:
            guard request.isBound,
                  let message = Self.boundMessage(request: request, answer: answer, ts: ts),
                  key.isValidSignature(sig, for: message) else { return .invalid }
            return .bound
        case nil:
            guard !knowsNewFormat,
                  let message = Self.message(reqID: reqID, nonce: nonce, answer: answer, ts: ts),
                  key.isValidSignature(sig, for: message) else { return .invalid }
            return .unbound
        default:
            return .invalid
        }
    }

    var payloadString: String {
        (try? JSONEncoder().encode(self))?.base64URLEncodedString() ?? ""
    }

    init?(payloadString: String) {
        guard let data = Data(base64URLEncoded: payloadString),
              let envelope = try? JSONDecoder().decode(VerifyAnswerEnvelope.self, from: data) else {
            return nil
        }
        self = envelope
    }

    init(reqID: String, nonce: Data, answer: Bool, ts: Double, sig: Data, v: Int? = nil) {
        self.reqID = reqID
        self.nonce = nonce
        self.answer = answer
        self.ts = ts
        self.sig = sig
        self.v = v
    }

    private static func message(reqID: String, nonce: Data, answer: Bool, ts: Double) -> Data? {
        guard let seconds = SignedMessage.seconds(ts) else { return nil }
        return Data(context.utf8) + Data(reqID.utf8) + nonce + Data([answer ? 1 : 0]) + seconds
    }

    private static func boundMessage(request: VerifyRequestEnvelope, answer: Bool, ts: Double) -> Data? {
        guard let question = request.signedQuestion,
              let seconds = SignedMessage.seconds(ts) else { return nil }
        return SignedMessage.build(boundContext, [question, Data([answer ? 1 : 0]), seconds])
    }
}

/// Spoken 6-digit codes for verification without any internet — powered by the
/// pairwise secret both phones derive from the exchanged keys.
enum OfflineCodes {
    static func randomChallenge() -> String {
        String(format: "%06d", Int.random(in: 0...999_999))
    }

    /// Response = first 6 digits of HMAC-SHA256(pairwise secret, context ‖ responder key ‖ challenge).
    ///
    /// Binding the *responder's* public key means my answer to a challenge is
    /// never the answer the checker expects from you: an impostor can't hand my
    /// own challenge back to me and replay my reply as theirs.
    static func response(secret: Data, responderKey: Data, challenge: String) -> String {
        let message = Data("kenni/v2/offline".utf8) + responderKey + Data(challenge.utf8)
        let mac = HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: secret))
        let bytes = Data(mac)
        // RFC 4226-style dynamic truncation → 6 decimal digits.
        let offset = Int(bytes[bytes.count - 1] & 0x0F)
        let value = (UInt32(bytes[offset] & 0x7F) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
        return String(format: "%06d", value % 1_000_000)
    }
}

/// Small messages only a contact can read: sealed with a key derived from the
/// pairwise secret. Used for family alerts, so the relay can't see their content.
enum PairwiseBox {
    static func seal(_ plaintext: Data, secret: Data, context: String) throws -> String {
        let box = try ChaChaPoly.seal(plaintext, using: key(secret, context))
        return box.combined.base64URLEncodedString()
    }

    static func open(_ sealed: String, secret: Data, context: String) throws -> Data {
        guard let data = Data(base64URLEncoded: sealed) else { throw BundleError.malformed }
        return try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: data), using: key(secret, context))
    }

    private static func key(_ secret: Data, _ context: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret),
                               info: Data(context.utf8), outputByteCount: 32)
    }
}
