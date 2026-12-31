import Foundation
import CryptoKit
import Testing
@testable import kenni

@MainActor
struct MeetTests {
    private let alice = try! KenniIdentity(entropy: Data(repeating: 1, count: 16))
    private let bob = try! KenniIdentity(entropy: Data(repeating: 2, count: 16))
    private let mallory = try! KenniIdentity(entropy: Data(repeating: 3, count: 16))

    private func session(_ identity: KenniIdentity, _ name: String,
                         checking person: (KenniIdentity, String)? = nil,
                         knowsNewFormat: Bool = false) throws -> MeetSession {
        try MeetSession(identity: identity, name: name, expected: person.map {
            .init(key: $0.0.publicKey, name: $0.1, knowsNewFormat: knowsNewFormat)
        })
    }

    /// Three scans, and both phones have proven themselves.
    @Test func bothSealsAreCompletedInThreeScans() throws {
        let a = try session(alice, "Alice"), b = try session(bob, "Bob")

        guard case .card(let aliceCard, let aliceNonce) = b.read(try a.card()) else {
            Issue.record("Bob should see Alice's card"); return
        }
        #expect(aliceCard.id == alice.publicKey && aliceCard.name == "Alice")

        let reply = try b.reply(to: aliceCard.id, nonce: aliceNonce)
        guard case .proved(let bobCard?, let bobKey, let bobNonce?) = a.read(reply) else {
            Issue.record("Bob's phone should have proven itself"); return
        }
        #expect(bobCard.name == "Bob" && bobKey == bob.publicKey)

        let finish = try a.finish(for: bobKey, nonce: bobNonce)
        #expect(b.read(finish) == .proved(nil, key: alice.publicKey, nonce: nil))
    }

    /// The false alarm: scanning a random or the wrong code said "impostor".
    @Test func wrongCodesOnlyGiveHints() throws {
        let a = try session(alice, "Alice", checking: (bob, "Bob"))
        #expect(a.read("https://example.com/menu") == .hint(.notKenni))
        #expect(a.read("WIFI:S:Home;T:WPA;P:secret;;") == .hint(.notKenni))
        #expect(a.read("") == .hint(.notKenni))
        #expect(a.read("KENNIR2:garbage") == .hint(.notKenni))
        #expect(a.read(try a.card()) == .hint(.ownCode))
        #expect(a.read(try session(mallory, "Mallory").card()) == .hint(.otherPerson(name: "Mallory")))
        #expect(a.read(try session(mallory, "bob").card()) == .hint(.sameNameOtherKey))
        // Bob's reply to the check before this one.
        let earlier = try session(alice, "Alice", checking: (bob, "Bob"))
        let late = try session(bob, "Bob").reply(to: alice.publicKey, nonce: earlier.nonce)
        #expect(a.read(late) == .hint(.olderCode))
    }

    /// A reply to exactly this check with the wrong key is the one real alarm.
    @Test func onlyAForgedReplyIsAnImpostor() throws {
        let a = try session(alice, "Alice", checking: (bob, "Bob"))
        let asHerself = try session(mallory, "Bob").reply(to: alice.publicKey, nonce: a.nonce)
        #expect(a.read(asHerself) == .impostor)
        // Bob's genuine card, but Mallory's signature.
        let bobsCard = try IdentityBundle.make(identity: bob, name: "Bob")
        let forged = MeetReply(bundle: bobsCard, echo: a.nonce, nonce: Data(repeating: 0, count: 16),
                               proof: try MeetProof.sign(for: alice.publicKey, nonce: a.nonce, identity: mallory))
        #expect(a.read(forged.qrString) == .impostor)
        #expect(a.read(MeetFinish(key: bob.publicKey, echo: a.nonce, proof: forged.proof).qrString) == .impostor)
    }

    /// Bob proves himself to Mallory. She can't show that to Alice.
    @Test func proofForSomeoneElseIsWorthless() throws {
        let a = try session(alice, "Alice", checking: (bob, "Bob"))
        let proofForMallory = try session(bob, "Bob").reply(to: mallory.publicKey, nonce: a.nonce)
        #expect(a.read(proofForMallory) == .impostor)
        // Nor can a proof be sent back to the one who made it.
        let own = try MeetProof.sign(for: alice.publicKey, nonce: a.nonce, identity: alice)
        #expect(!MeetProof.isValid(own, from: alice.publicKey, for: alice.publicKey, nonce: a.nonce))
    }

    @Test func olderKENNIStillWorksUntilTheyUpdate() throws {
        let old = try session(alice, "Alice", checking: (bob, "Bob"))
        let response = try VerifyResponse.make(challenge: old.oldChallenge, identity: bob).qrString
        #expect(old.read(response) == .proved(nil, key: bob.publicKey, nonce: nil))
        // Their old reply to the check before: a hint, not an alarm.
        let stale = try VerifyResponse.make(challenge: .make(), identity: bob).qrString
        #expect(old.read(stale) == .hint(.olderCode))
        let forged = try VerifyResponse.make(challenge: old.oldChallenge, identity: mallory).qrString
        #expect(old.read(forged) == .impostor)

        let challenge = try VerifyChallenge.make()
        #expect(old.read(challenge.qrString) == .oldChallenge(challenge))
        #expect(try session(alice, "Alice").read(challenge.qrString) == .hint(.openPersonFirst))

        let updated = try session(alice, "Alice", checking: (bob, "Bob"), knowsNewFormat: true)
        #expect(updated.read(challenge.qrString) == .hint(.outdatedFormat))
        let downgrade = try VerifyResponse.make(challenge: updated.oldChallenge, identity: bob).qrString
        #expect(updated.read(downgrade) == .hint(.outdatedFormat))
    }

    /// KENNI 1.0 decodes the new code as a normal card, and we read its cards
    /// and links.
    @Test func cardsWorkInBothDirections() throws {
        let a = try session(alice, "Alice")
        let card = try IdentityBundle.make(identity: bob, name: "Bob")
        #expect(IdentityBundle(qrString: try a.card())?.id == alice.publicKey)
        #expect(a.read(card.qrString) == .plainCard(card))
        #expect(a.read(try #require(card.shareURL).absoluteString) == .plainCard(card))
    }

    @Test func forgedCardsAreRejected() throws {
        let card = try IdentityBundle.make(identity: bob, name: "Bob")
        let renamed = IdentityBundle(v: 1, id: card.id, ka: card.ka, name: "Alice", sig: card.sig)
        #expect(try session(alice, "Alice").read(
            LiveCard(bundle: renamed, nonce: Data(count: 16)).qrString) == .hint(.notKenni))
    }
}
