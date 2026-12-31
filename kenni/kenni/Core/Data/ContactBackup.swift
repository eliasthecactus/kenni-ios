import Foundation
import CryptoKit
import SwiftData

/// The encrypted contact backup. The recovery phrase brings your key back, this
/// brings back the people: their keys, names and completed seals.
///
/// Sealed with a key derived from the identity, so the relay stores bytes it
/// can't read. Photos stay on the phone.
struct ContactBackup: Codable, Equatable {
    struct Entry: Codable, Equatable {
        let idKey: Data
        let kaKey: Data
        var name: String
        var nickname: String?
        var trust: String
        var method: String
        var addedAt: Date
        var verifiedAt: Date?
        var isFamily: Bool?
        var receivesFailureAlerts: Bool?
        var colorIndex: Int?
        var usesNewFormat: Bool?
        var phoneNumber: String?
    }

    static let version = 1
    var version = Self.version
    var savedAt: Date
    var contacts: [Entry]

    // MARK: Sealing

    private static let associatedData = Data("kenni/v1/contact-backup".utf8)
    /// Sealed blobs are padded to a multiple of this, so their size says little
    /// about the number of contacts.
    static let blockSize = 8_192

    enum Failure: Error { case unreadable, tooLarge }

    func sealed(with key: SymmetricKey) throws -> String {
        let json = try JSONEncoder().encode(self)
        // 4-byte length, the JSON, then zeros up to the next block.
        var plaintext = withUnsafeBytes(of: UInt32(json.count).bigEndian) { Data($0) } + json
        let remainder = plaintext.count % Self.blockSize
        if remainder > 0 { plaintext.append(Data(count: Self.blockSize - remainder)) }
        let box = try ChaChaPoly.seal(plaintext, using: key, authenticating: Self.associatedData)
        let blob = box.combined.base64URLEncodedString()
        guard blob.utf8.count < 1_000_000 else { throw Failure.tooLarge }
        return blob
    }

    init(sealed blob: String, key: SymmetricKey) throws {
        guard let data = Data(base64URLEncoded: blob),
              let box = try? ChaChaPoly.SealedBox(combined: data),
              let plaintext = try? ChaChaPoly.open(box, using: key,
                                                   authenticating: Self.associatedData),
              plaintext.count >= 4 else { throw Failure.unreadable }
        let length = plaintext.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        guard length <= plaintext.count - 4,
              let backup = try? JSONDecoder().decode(ContactBackup.self,
                                                     from: Data(plaintext.dropFirst(4).prefix(length))),
              backup.version == Self.version else { throw Failure.unreadable }
        self = backup
    }

    init(savedAt: Date = .now, contacts: [Entry]) {
        self.savedAt = savedAt
        self.contacts = contacts
    }

    // MARK: Merging

    /// What to upload: this phone's contacts, plus people only the stored backup
    /// knows (added on your other phone), minus everyone removed here.
    static func merged(local: [Entry], stored: [Entry], removed: Set<Data>) -> [Entry] {
        let known = Set(local.map(\.idKey))
        return (local + stored.filter { !known.contains($0.idKey) && !removed.contains($0.idKey) })
            .sorted { $0.addedAt < $1.addedAt }
    }

    /// Adds the people this phone doesn't have yet. Existing contacts stay as
    /// they are. Returns how many were added.
    @MainActor
    @discardableResult
    func restore(into context: ModelContext) throws -> Int {
        let known = Set(ContactBook.all(in: context).map(\.idKey))
        var added = 0
        for entry in contacts where !known.contains(entry.idKey) {
            guard entry.idKey.count == 32, entry.kaKey.count == 32 else { continue }
            context.insert(entry.contact)
            Self.forgetRemoval(of: entry.idKey)
            added += 1
        }
        try context.save()
        ContactBook.assignMissingColors(in: context)
        return added
    }

    // MARK: Removed contacts

    private static let removedKey = "kenni.backup.removed"

    static var removed: Set<Data> {
        Set((UserDefaults.standard.array(forKey: removedKey) as? [Data]) ?? [])
    }

    static func rememberRemoval(of key: Data) {
        UserDefaults.standard.set(Array(removed.union([key])), forKey: removedKey)
    }

    static func forgetAllRemovals() {
        UserDefaults.standard.removeObject(forKey: removedKey)
    }

    static func forgetRemoval(of key: Data) {
        guard removed.contains(key) else { return }
        UserDefaults.standard.set(Array(removed.subtracting([key])), forKey: removedKey)
    }
}

extension ContactBackup.Entry {
    @MainActor
    init(_ contact: Contact) {
        self.init(idKey: contact.idKey, kaKey: contact.kaKey, name: contact.name,
                  nickname: contact.nickname, trust: contact.trustLevelRaw,
                  method: contact.methodRaw, addedAt: contact.addedAt,
                  verifiedAt: contact.verifiedAt, isFamily: contact.isFamily,
                  receivesFailureAlerts: contact.receivesFailureAlerts,
                  colorIndex: contact.colorIndex, usesNewFormat: contact.usesNewFormat,
                  phoneNumber: contact.phoneNumber)
    }

    @MainActor
    var contact: Contact {
        let contact = Contact(idKey: idKey, kaKey: kaKey, name: name,
                              trustLevel: TrustLevel(rawValue: trust) ?? .exchanged,
                              method: ExchangeMethod(rawValue: method) ?? .link,
                              addedAt: addedAt, nickname: nickname)
        contact.verifiedAt = verifiedAt
        contact.isFamily = isFamily
        contact.receivesFailureAlerts = receivesFailureAlerts
        contact.colorIndex = colorIndex
        contact.usesNewFormat = usesNewFormat
        contact.phoneNumber = phoneNumber
        return contact
    }
}
