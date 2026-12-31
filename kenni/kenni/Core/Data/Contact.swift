import Foundation
import SwiftData

enum TrustLevel: String {
    /// Keys exchanged (QR or link) — signature checked, but liveness not proven.
    case exchanged
    /// Passed an in-person live challenge — this human holds this key.
    case verified
}

enum ExchangeMethod: String {
    case qr
    case link
}

@Model
final class Contact {
    @Attribute(.unique) var idKey: Data  // Ed25519 public key — the contact's identity
    var kaKey: Data                       // X25519 public key
    /// The name they gave themselves (signed in their identity card).
    var name: String
    var avatarData: Data?
    /// Legacy: the pairwise secret used to be stored here. It is now derived on
    /// demand from the keys (see `pairwiseSecret(with:)`) and this is kept empty,
    /// so the secret never ends up in device backups.
    var pairwiseSecret: Data
    var trustLevelRaw: String
    var methodRaw: String
    var addedAt: Date
    var verifiedAt: Date?
    /// The name *you* gave them. Shown instead of `name` when set.
    var nickname: String?
    /// What they called themselves before their latest card changed it.
    var previousName: String?
    var isFamily: Bool?
    /// Tell this person when one of your checks fails (family helper).
    var receivesFailureAlerts: Bool?
    /// Which of the person colours this phone gave them (see `PersonColor`).
    /// Picked here, never by them, so an impostor can't choose a familiar one.
    var colorIndex: Int?
    /// They have used the version 2 formats, so version 1 isn't accepted from
    /// them any more. Never goes back.
    var usesNewFormat: Bool?
    /// The number *you* saved for them, for "Call the real …".
    var phoneNumber: String?

    init(idKey: Data, kaKey: Data, name: String,
         trustLevel: TrustLevel = .exchanged, method: ExchangeMethod = .qr,
         addedAt: Date = .now, nickname: String? = nil) {
        self.idKey = idKey
        self.kaKey = kaKey
        self.name = name
        self.pairwiseSecret = Data()
        self.trustLevelRaw = trustLevel.rawValue
        self.methodRaw = method.rawValue
        self.addedAt = addedAt
        self.nickname = nickname
    }

    var trustLevel: TrustLevel {
        get { TrustLevel(rawValue: trustLevelRaw) ?? .exchanged }
        set { trustLevelRaw = newValue.rawValue }
    }

    var method: ExchangeMethod { ExchangeMethod(rawValue: methodRaw) ?? .qr }

    var displayName: String {
        if let nickname, !nickname.trimmingCharacters(in: .whitespaces).isEmpty { return nickname }
        return name
    }

    var family: Bool {
        get { isFamily ?? false }
        set { isFamily = newValue }
    }

    var knowsNewFormat: Bool { usesNewFormat ?? false }

    var isHelper: Bool { receivesFailureAlerts ?? false }

    var fingerprint: String { KenniIdentity.fingerprint(of: idKey) }

    var initials: String {
        displayName.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined()
    }

    /// X25519 shared secret — identical on both phones, never transmitted or stored.
    func pairwiseSecret(with identity: KenniIdentity) throws -> Data {
        try Pairwise.secret(myAgreementKey: identity.agreementKey, theirAgreementKey: kaKey)
    }

    /// Another contact already shown under (nearly) the same name — the classic
    /// impersonation setup: "it's me, new number".
    static func nameClash(_ name: String, in contacts: [Contact], excluding key: Data) -> Contact? {
        let wanted = normalized(name)
        guard !wanted.isEmpty else { return nil }
        return contacts.first { contact in
            contact.idKey != key
                && (normalized(contact.name) == wanted || normalized(contact.displayName) == wanted)
        }
    }

    static func sameName(_ a: String, _ b: String) -> Bool {
        let wanted = normalized(a)
        return !wanted.isEmpty && wanted == normalized(b)
    }

    private static func normalized(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }
}

enum VerificationKind: String {
    case inPerson
    case call
    case offline
}

enum VerificationOutcome: String {
    case passed
    /// They answered "that's not me" — someone is impersonating them.
    case denied
    case timeout
    /// The answer wasn't signed with their key.
    case invalid
    /// Wrong codes / wrong in-person reply.
    case failed
}

@Model
final class VerificationRecord {
    var contactIdKey: Data
    var kindRaw: String
    var succeeded: Bool
    var date: Date
    var outcomeRaw: String?

    init(contactIdKey: Data, kind: VerificationKind, outcome: VerificationOutcome,
         date: Date = .now) {
        self.contactIdKey = contactIdKey
        self.kindRaw = kind.rawValue
        self.succeeded = outcome == .passed
        self.outcomeRaw = outcome.rawValue
        self.date = date
    }

    var kind: VerificationKind { VerificationKind(rawValue: kindRaw) ?? .inPerson }

    var outcome: VerificationOutcome {
        outcomeRaw.flatMap(VerificationOutcome.init) ?? (succeeded ? .passed : .failed)
    }
}
