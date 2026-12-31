import Foundation
import CryptoKit
import SwiftData
import Testing
@testable import kenni

@MainActor
struct ContactTokenTests {
    private let alice = try! KenniIdentity(entropy: Data(repeating: 1, count: 16))
    private let bob = try! KenniIdentity(entropy: Data(repeating: 2, count: 16))

    private func contact(_ identity: KenniIdentity, _ name: String) -> Contact {
        Contact(idKey: identity.publicKey, kaKey: identity.agreementKey.publicKey.rawRepresentation, name: name)
    }

    /// What Alice sends is on Bob's list, and nothing else gets her in.
    @Test func bothSidesAgreeOnTheToken() throws {
        let secret = try contact(bob, "Bob").pairwiseSecret(with: alice)
        let sent = ContactToken.token(secret: secret, recipient: bob.publicKey)
        let bobsList = RelaySync.expectedTokens(from: [contact(alice, "Alice")], identity: bob)
        #expect(bobsList.contains(ContactToken.digest(sent)))
        // Not the other way round: a token for Bob doesn't open Alice's door.
        let alicesList = RelaySync.expectedTokens(from: [contact(bob, "Bob")], identity: alice)
        #expect(!alicesList.contains(ContactToken.digest(sent)))
    }

    @Test func theListHidesHowManyContactsThereAre() throws {
        let people = try (10..<27).map { contact(try KenniIdentity(entropy: Data(repeating: $0, count: 16)), "P\($0)") }
        let none = RelaySync.expectedTokens(from: [], identity: alice)
        let three = RelaySync.expectedTokens(from: Array(people.prefix(3)), identity: alice)
        let seventeen = RelaySync.expectedTokens(from: people, identity: alice)
        #expect(none.count == 16 && three.count == 16 && seventeen.count == 32)
        #expect(three == three.sorted() && Set(seventeen).count == 32)
        // The stand-ins stay the same, so two uploads don't tell them apart.
        #expect(three == RelaySync.expectedTokens(from: Array(people.prefix(3)), identity: alice))
        #expect(Set(none).intersection(three).count == 13)
    }

    @Test func strangersAreOnlyTurnedAwayOnceEveryoneHasUpdated() {
        let a = contact(alice, "Alice"), b = contact(bob, "Bob")
        #expect(!RelaySync.canTurnStrangersAway([]))
        a.usesNewFormat = true
        #expect(!RelaySync.canTurnStrangersAway([a, b]))
        b.usesNewFormat = true
        #expect(RelaySync.canTurnStrangersAway([a, b]))
    }
}

@MainActor
struct ContactBackupTests {
    private let identity = try! KenniIdentity(entropy: Data(repeating: 1, count: 16))

    private func entry(_ byte: UInt8, _ name: String) -> ContactBackup.Entry {
        let contact = Contact(idKey: Data(repeating: byte, count: 32), kaKey: Data(repeating: byte, count: 32),
                              name: name, trustLevel: .verified,
                              addedAt: Date(timeIntervalSinceReferenceDate: Double(byte)), nickname: "N\(byte)")
        contact.isFamily = true
        contact.colorIndex = 4
        contact.usesNewFormat = true
        contact.phoneNumber = "+41 79 000 00 00"
        return .init(contact)
    }

    private func emptyContext() throws -> ModelContext {
        ModelContext(try ModelContainer(for: Contact.self, UserProfile.self, VerificationRecord.self,
                                        configurations: .init(isStoredInMemoryOnly: true)))
    }

    @Test func comesBackCompletely() throws {
        let backup = ContactBackup(savedAt: Date(timeIntervalSinceReferenceDate: 5), contacts: [entry(1, "Nora"), entry(2, "Tim")])
        let blob = try backup.sealed(with: identity.backupKey)
        let opened = try ContactBackup(sealed: blob, key: identity.backupKey)
        #expect(opened == backup)
        let context = try emptyContext()
        #expect(try opened.restore(into: context) == 2)
        #expect(ContactBook.all(in: context).map(ContactBackup.Entry.init) == backup.contacts)
        // Twice doesn't add anyone twice.
        #expect(try opened.restore(into: context) == 0)
    }

    @Test func onlyYourOwnKeyOpensIt() throws {
        let blob = try ContactBackup(contacts: [entry(1, "Nora")]).sealed(with: identity.backupKey)
        let other = try KenniIdentity(entropy: Data(repeating: 2, count: 16))
        #expect(throws: ContactBackup.Failure.unreadable) { try ContactBackup(sealed: blob, key: other.backupKey) }
        var changed = Array(blob)
        changed[100] = changed[100] == "A" ? "B" : "A"
        #expect(throws: ContactBackup.Failure.unreadable) {
            try ContactBackup(sealed: String(changed), key: identity.backupKey)
        }
        #expect(throws: ContactBackup.Failure.unreadable) { try ContactBackup(sealed: "", key: identity.backupKey) }
        #expect(!blob.contains("Nora"))
    }

    @Test func theSizeSaysLittle() throws {
        let one = try ContactBackup(contacts: [entry(1, "Nora")]).sealed(with: identity.backupKey)
        let ten = try ContactBackup(contacts: (1...10).map { entry($0, "Person \($0)") }).sealed(with: identity.backupKey)
        #expect(one.count == ten.count)
    }

    /// Two phones, one identity: nobody gets lost, and removed people stay gone.
    @Test func mergesTwoPhones() {
        let nora = entry(1, "Nora"), tim = entry(2, "Tim"), sara = entry(3, "Sara")
        let merged = ContactBackup.merged(local: [sara, nora], stored: [nora, tim], removed: [])
        #expect(merged.map(\.name) == ["Nora", "Tim", "Sara"])
        #expect(ContactBackup.merged(local: [nora], stored: [nora, tim], removed: [tim.idKey]) == [nora])
    }
}
