import Foundation
import CryptoKit
import Testing
@testable import kenni

/// Version 2: an answer only counts for the person who asked and for the
/// conversation they asked about.
@MainActor
struct BoundAnswerTests {
    private let alice = try! KenniIdentity(entropy: Data(repeating: 1, count: 16))
    private let bob = try! KenniIdentity(entropy: Data(repeating: 2, count: 16))
    private let mallory = try! KenniIdentity(entropy: Data(repeating: 3, count: 16))

    private func ask(_ from: KenniIdentity, _ to: KenniIdentity,
                     _ channel: ConversationChannel = .phone) throws -> VerifyRequestEnvelope {
        try .make(identity: from, to: to.publicKey, channel: channel)
    }

    /// The same question as KENNI 1.0 sends it.
    private func withoutVersion2(_ request: VerifyRequestEnvelope) -> VerifyRequestEnvelope {
        VerifyRequestEnvelope(reqID: request.reqID, nonce: request.nonce, from: request.from,
                              to: request.to, ts: request.ts, sig: request.sig)
    }

    /// The attack that version 1 allowed: Mallory calls Alice as "Bob" while
    /// talking to the real Bob. Bob confirms to Mallory, who passes that on.
    @Test func answerForSomeoneElseIsWorthless() throws {
        let fromAlice = try ask(alice, bob)
        // Mallory reuses Alice's number and nonce in a question of her own.
        let ts = Date().timeIntervalSince1970
        let signed = SignedMessage.build("kenni/v2/verify-req", [
            mallory.publicKey, bob.publicKey, Data(fromAlice.reqID.utf8), fromAlice.nonce,
            Data("phone".utf8), try #require(SignedMessage.seconds(ts)),
        ])
        let v1 = Data("kenni/v1/verify-req".utf8) + Data(fromAlice.reqID.utf8) + fromAlice.nonce
            + mallory.publicKey + bob.publicKey + (try #require(SignedMessage.seconds(ts)))
        let fromMallory = VerifyRequestEnvelope(
            reqID: fromAlice.reqID, nonce: fromAlice.nonce, from: mallory.publicKey,
            to: bob.publicKey, ts: ts, sig: try mallory.signingKey.signature(for: v1),
            v: 2, ch: "phone", sig2: try mallory.signingKey.signature(for: signed))
        // For Bob it's a perfectly good question, from Mallory.
        #expect(fromMallory.isValid(expectedFrom: mallory.publicKey))

        let answer = try VerifyAnswerEnvelope.make(request: fromMallory, answer: true, identity: bob)
        #expect(answer.check(request: fromMallory, responderKey: bob.publicKey, knowsNewFormat: true) == .bound)
        #expect(answer.check(request: fromAlice, responderKey: bob.publicKey, knowsNewFormat: false) == .invalid)
    }

    @Test func changingTheChannelBreaksTheQuestion() throws {
        let request = try ask(alice, bob, .message)
        let changed = VerifyRequestEnvelope(
            reqID: request.reqID, nonce: request.nonce, from: request.from, to: request.to,
            ts: request.ts, sig: request.sig, v: 2, ch: "phone", sig2: request.sig2)
        #expect(request.isValid(expectedFrom: alice.publicKey))
        #expect(request.channel == .message)
        #expect(!changed.isValid(expectedFrom: alice.publicKey))
    }

    /// Removing half of version 2 isn't a way around it.
    @Test func halfOfVersion2IsRejected() throws {
        let request = try ask(alice, bob)
        for (v, ch, sig2) in [(2, "phone", nil), (nil, "phone", request.sig2), (3, "phone", request.sig2),
                              (2, nil, request.sig2)] as [(Int?, String?, Data?)] {
            let partial = VerifyRequestEnvelope(
                reqID: request.reqID, nonce: request.nonce, from: request.from, to: request.to,
                ts: request.ts, sig: request.sig, v: v, ch: ch, sig2: sig2)
            #expect(!partial.isValid(expectedFrom: alice.publicKey))
        }
    }

    @Test func oldAnswersAreWorthLessAndLaterNothing() throws {
        let request = try ask(alice, bob)
        // KENNI 1.0 ignores the new fields and answers in its own format.
        let old = try VerifyAnswerEnvelope.make(request: withoutVersion2(request), answer: true,
                                                identity: bob)
        #expect(old.v == nil)
        #expect(old.check(request: request, responderKey: bob.publicKey, knowsNewFormat: false) == .unbound)
        // Once Bob has used the new format, the old one is a red flag.
        #expect(old.check(request: request, responderKey: bob.publicKey, knowsNewFormat: true) == .invalid)
    }

    @Test func bothVersionsSurviveTheRelay() throws {
        let request = try ask(alice, bob, .video)
        let received = try #require(VerifyRequestEnvelope(payloadString: request.payloadString))
        #expect(received.isBound && received.channel == .video)
        #expect(received.isValid(expectedFrom: alice.publicKey))
        let old = try #require(VerifyRequestEnvelope(payloadString: withoutVersion2(request).payloadString))
        #expect(!old.isBound && old.channel == nil)
        #expect(old.isValid(expectedFrom: alice.publicKey))
    }

    /// A timestamp like 1e300 used to crash the app.
    @Test func absurdTimestampsDontCrash() throws {
        let request = try ask(alice, bob)
        for ts in [1e300, -1e300, .infinity, .nan] {
            let broken = VerifyRequestEnvelope(
                reqID: request.reqID, nonce: request.nonce, from: request.from, to: request.to,
                ts: ts, sig: request.sig, v: 2, ch: "phone", sig2: request.sig2)
            #expect(!broken.isValid(expectedFrom: nil))
            let answer = VerifyAnswerEnvelope(reqID: request.reqID, nonce: request.nonce, answer: true,
                                              ts: ts, sig: request.sig, v: 2)
            #expect(answer.check(request: request, responderKey: bob.publicKey, knowsNewFormat: false) == .invalid)
        }
    }
}
