import Foundation
import CryptoKit

/// Two phones completing each other's seals when their owners meet.
///
///     A shows    card A + nonce a
///     B scans, shows   card B + nonce b + signature(B, for A, over a)
///     A scans: B's phone holds B's key.  A shows   signature(A, for B, over b)
///     B scans: A's phone holds A's key.
///
/// Every signature names both people, so a reply can't be passed on to somebody
/// else's check. Works without internet.
struct MeetSession {
    static let nonceLength = 16

    /// The person this check is about. Nil when simply meeting someone new.
    struct Expected {
        let key: Data
        let name: String
        /// Has used the new format before, so the old one isn't accepted any more.
        let knowsNewFormat: Bool
    }

    /// Why a code didn't help. The camera keeps running for all of these.
    enum Hint: Equatable {
        case notKenni
        case ownCode
        /// A genuine reply, but to an earlier check.
        case olderCode
        /// Someone else's seal while checking one particular person.
        case otherPerson(name: String)
        /// Same name as the person we're checking, but not the key we saved.
        case sameNameOtherKey
        /// Only makes sense from the person's own page (KENNI 1.0 codes).
        case openPersonFirst
        /// The old format from someone who already uses the new one.
        case outdatedFormat
    }

    enum Outcome: Equatable {
        /// Their live card: confirm it's you, then show them `reply`.
        case card(IdentityBundle, nonce: Data)
        /// A card without a nonce (KENNI 1.0): they can be added, nothing is proven.
        case plainCard(IdentityBundle)
        /// Their phone just proved it holds this key. `nonce` is set when they
        /// want proof from us in return.
        case proved(IdentityBundle?, key: Data, nonce: Data?)
        /// KENNI 1.0 asks us to prove ourselves.
        case oldChallenge(VerifyChallenge)
        /// A reply to exactly this check that wasn't signed with the saved key.
        case impostor
        case hint(Hint)
    }

    let identity: KenniIdentity
    let name: String
    let expected: Expected?
    /// Fresh for every session, shown inside our card and our reply.
    let nonce: Data
    /// Shown instead of our card to someone still on KENNI 1.0.
    let oldChallenge: VerifyChallenge

    init(identity: KenniIdentity, name: String, expected: Expected? = nil) throws {
        self.identity = identity
        self.name = name
        self.expected = expected
        nonce = try SecureRandom.bytes(Self.nonceLength)
        oldChallenge = try VerifyChallenge.make()
    }

    private var ownKey: Data { identity.publicKey }

    // MARK: What we show

    func card() throws -> String {
        try LiveCard(bundle: IdentityBundle.make(identity: identity, name: name), nonce: nonce).qrString
    }

    func reply(to key: Data, nonce theirNonce: Data) throws -> String {
        try MeetReply(bundle: IdentityBundle.make(identity: identity, name: name),
                      echo: theirNonce, nonce: nonce,
                      proof: MeetProof.sign(for: key, nonce: theirNonce, identity: identity)).qrString
    }

    func finish(for key: Data, nonce theirNonce: Data) throws -> String {
        try MeetFinish(key: ownKey, echo: theirNonce,
                       proof: MeetProof.sign(for: key, nonce: theirNonce, identity: identity)).qrString
    }

    // MARK: What we scan

    func read(_ raw: String) -> Outcome {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if code.hasPrefix(MeetReply.qrPrefix) { return readReply(code) }
        if code.hasPrefix(MeetFinish.qrPrefix) { return readFinish(code) }
        if code.hasPrefix(VerifyChallenge.qrPrefix) { return readOldChallenge(code) }
        if code.hasPrefix(VerifyResponse.qrPrefix) { return readOldResponse(code) }
        guard let card = LiveCard(code: code) else { return .hint(.notKenni) }
        guard card.bundle.id != ownKey else { return .hint(.ownCode) }
        if let other = otherPerson(card.bundle) { return .hint(other) }
        if let nonce = card.nonce { return .card(card.bundle, nonce: nonce) }
        return .plainCard(card.bundle)
    }

    private func readReply(_ code: String) -> Outcome {
        guard let reply = MeetReply(qrString: code) else { return .hint(.notKenni) }
        guard reply.bundle.id != ownKey else { return .hint(.ownCode) }
        guard reply.echo == nonce else { return .hint(.olderCode) }
        let isGenuine = reply.bundle.isValid
            && MeetProof.isValid(reply.proof, from: reply.bundle.id, for: ownKey, nonce: nonce)
        if let expected {
            // It answers this very check, so a wrong key is a real alarm.
            guard isGenuine, reply.bundle.id == expected.key else { return .impostor }
        } else if !isGenuine {
            return .hint(.notKenni)
        }
        return .proved(reply.bundle, key: reply.bundle.id, nonce: reply.nonce)
    }

    private func readFinish(_ code: String) -> Outcome {
        guard let finish = MeetFinish(qrString: code) else { return .hint(.notKenni) }
        guard finish.key != ownKey else { return .hint(.ownCode) }
        guard finish.echo == nonce else { return .hint(.olderCode) }
        let isGenuine = MeetProof.isValid(finish.proof, from: finish.key, for: ownKey, nonce: nonce)
        if let expected {
            guard isGenuine, finish.key == expected.key else { return .impostor }
        } else if !isGenuine {
            return .hint(.notKenni)
        }
        return .proved(nil, key: finish.key, nonce: nil)
    }

    private func readOldChallenge(_ code: String) -> Outcome {
        guard let challenge = VerifyChallenge(qrString: code) else { return .hint(.notKenni) }
        // The old challenge doesn't say who is asking, so only answer it for
        // the person whose page is open, and only while they use KENNI 1.0.
        guard let expected else { return .hint(.openPersonFirst) }
        guard !expected.knowsNewFormat else { return .hint(.outdatedFormat) }
        return .oldChallenge(challenge)
    }

    private func readOldResponse(_ code: String) -> Outcome {
        guard let response = VerifyResponse(qrString: code) else { return .hint(.notKenni) }
        guard response.id != ownKey else { return .hint(.ownCode) }
        guard let expected else { return .hint(.openPersonFirst) }
        guard response.n == oldChallenge.n else { return .hint(.olderCode) }
        guard !expected.knowsNewFormat else { return .hint(.outdatedFormat) }
        guard response.isValid(challenge: oldChallenge, expectedKey: expected.key) else {
            return .impostor
        }
        return .proved(nil, key: expected.key, nonce: nil)
    }

    private func otherPerson(_ bundle: IdentityBundle) -> Hint? {
        guard let expected, bundle.id != expected.key else { return nil }
        return Contact.sameName(bundle.name, expected.name)
            ? .sameNameOtherKey : .otherPerson(name: bundle.name)
    }
}

/// Proof that a phone holds its key, made for one other person and one nonce.
enum MeetProof {
    private static let context = "kenni/v2/meet"

    static func sign(for verifier: Data, nonce: Data, identity: KenniIdentity) throws -> Data {
        let own = identity.publicKey
        return try identity.signingKey.signature(for: message(from: own, for: verifier, nonce: nonce))
    }

    static func isValid(_ proof: Data, from prover: Data, for verifier: Data, nonce: Data) -> Bool {
        guard prover != verifier,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: prover) else { return false }
        return key.isValidSignature(proof, for: message(from: prover, for: verifier, nonce: nonce))
    }

    private static func message(from prover: Data, for verifier: Data, nonce: Data) -> Data {
        SignedMessage.build(context, [verifier, prover, nonce])
    }
}

/// Our identity card plus a fresh nonce. KENNI 1.0 reads it as a normal card,
/// because it ignores fields it doesn't know.
struct LiveCard {
    let bundle: IdentityBundle
    let nonce: Data?

    private struct Payload: Codable {
        let v: Int
        let id: Data
        let ka: Data
        let name: String
        let sig: Data
        let n: Data?
    }

    init(bundle: IdentityBundle, nonce: Data?) {
        self.bundle = bundle
        self.nonce = nonce
    }

    /// Reads a scanned card, or a pasted share link (the card rides in `?b=`).
    init?(code: String) {
        let encoded: String
        if code.hasPrefix(IdentityBundle.qrPrefix) {
            encoded = String(code.dropFirst(IdentityBundle.qrPrefix.count))
        } else if let param = URLComponents(string: code)?.queryItems?.first(where: { $0.name == "b" })?.value {
            encoded = param
        } else {
            return nil
        }
        guard let data = Data(base64URLEncoded: encoded),
              let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        let bundle = IdentityBundle(v: payload.v, id: payload.id, ka: payload.ka,
                                    name: payload.name, sig: payload.sig)
        guard bundle.isValid else { return nil }
        self.bundle = bundle
        nonce = payload.n?.count == MeetSession.nonceLength ? payload.n : nil
    }

    var qrString: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let payload = Payload(v: bundle.v, id: bundle.id, ka: bundle.ka, name: bundle.name,
                              sig: bundle.sig, n: nonce)
        guard let json = try? encoder.encode(payload) else { return "" }
        return IdentityBundle.qrPrefix + json.base64URLEncodedString()
    }
}

/// "Here is my card, and proof for your nonce." Packed as raw bytes, which keeps
/// the QR code small enough to scan easily.
struct MeetReply {
    static let qrPrefix = "KENNIR2:"
    private static let fixedLength = 32 + 32 + 64 + 16 + 16 + 64

    let bundle: IdentityBundle
    let echo: Data
    let nonce: Data
    let proof: Data

    var qrString: String {
        let packed = bundle.id + bundle.ka + bundle.sig + echo + nonce + proof + Data(bundle.name.utf8)
        return Self.qrPrefix + packed.base64URLEncodedString()
    }

    init(bundle: IdentityBundle, echo: Data, nonce: Data, proof: Data) {
        self.bundle = bundle
        self.echo = echo
        self.nonce = nonce
        self.proof = proof
    }

    /// Only takes the code apart. Whether it is genuine is `MeetSession`'s job.
    init?(qrString: String) {
        guard qrString.hasPrefix(Self.qrPrefix),
              let data = Data(base64URLEncoded: String(qrString.dropFirst(Self.qrPrefix.count))),
              data.count >= Self.fixedLength else { return nil }
        var rest = data
        func take(_ count: Int) -> Data {
            defer { rest = Data(rest.dropFirst(count)) }
            return Data(rest.prefix(count))
        }
        let id = take(32), ka = take(32), sig = take(64)
        echo = take(MeetSession.nonceLength)
        nonce = take(MeetSession.nonceLength)
        proof = take(64)
        guard let name = String(data: rest, encoding: .utf8) else { return nil }
        bundle = IdentityBundle(v: 1, id: id, ka: ka, name: name, sig: sig)
    }
}

/// The last step: proof for the other person's nonce.
struct MeetFinish {
    static let qrPrefix = "KENNIF2:"

    let key: Data
    let echo: Data
    let proof: Data

    var qrString: String { Self.qrPrefix + (key + echo + proof).base64URLEncodedString() }

    init(key: Data, echo: Data, proof: Data) {
        self.key = key
        self.echo = echo
        self.proof = proof
    }

    init?(qrString: String) {
        guard qrString.hasPrefix(Self.qrPrefix),
              let data = Data(base64URLEncoded: String(qrString.dropFirst(Self.qrPrefix.count))),
              data.count == 32 + MeetSession.nonceLength + 64 else { return nil }
        key = Data(data.prefix(32))
        echo = Data(data.dropFirst(32).prefix(MeetSession.nonceLength))
        proof = Data(data.suffix(64))
    }
}
