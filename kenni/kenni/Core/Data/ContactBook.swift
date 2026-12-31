import Foundation
import SwiftData

/// Every change to the contact list goes through here, so the relay's token list
/// and the encrypted backup always follow.
@MainActor
enum ContactBook {
    static func all(in context: ModelContext) -> [Contact] {
        (try? context.fetch(FetchDescriptor<Contact>(sortBy: [SortDescriptor(\.addedAt)]))) ?? []
    }

    static func contact(for key: Data, in context: ModelContext) -> Contact? {
        try? context.fetch(FetchDescriptor<Contact>(predicate: #Predicate { $0.idKey == key })).first
    }

    /// Saves a scanned or linked identity card. Existing contacts keep the label
    /// you know them by: if their card now carries a different name, the old one
    /// stays as your nickname and the change is shown on their page.
    @discardableResult
    static func save(_ bundle: IdentityBundle, method: ExchangeMethod, nickname: String? = nil,
                     in context: ModelContext) throws -> Contact {
        let contacts = all(in: context)
        let nickname = nickname?.trimmingCharacters(in: .whitespaces)
        let saved: Contact
        if let existing = contacts.first(where: { $0.idKey == bundle.id }) {
            if existing.name != bundle.name {
                if existing.nickname == nil { existing.nickname = existing.name }
                existing.previousName = existing.name
                existing.name = bundle.name
            }
            existing.kaKey = bundle.ka
            if let nickname, !nickname.isEmpty, nickname != existing.displayName {
                existing.nickname = nickname
            }
            saved = existing
        } else {
            let custom = (nickname?.isEmpty == false && nickname != bundle.name) ? nickname : nil
            saved = Contact(idKey: bundle.id, kaKey: bundle.ka, name: bundle.name,
                            method: method, nickname: custom)
            saved.colorIndex = PersonColor.pick(for: saved, among: contacts)
            context.insert(saved)
        }
        ContactBackup.forgetRemoval(of: bundle.id)
        try context.save()
        changed()
        return saved
    }

    static func remove(_ contact: Contact, in context: ModelContext) {
        ContactBackup.rememberRemoval(of: contact.idKey)
        context.delete(contact)
        save(context)
    }

    /// Their phone proved in person that it holds this key: the seal is complete.
    static func completeSeal(of contact: Contact, usingNewFormat: Bool, in context: ModelContext) {
        contact.trustLevel = .verified
        contact.verifiedAt = .now
        if usingNewFormat { contact.usesNewFormat = true }
        save(context)
    }

    /// A correctly signed version 2 message arrived from this contact.
    static func markNewFormat(_ contact: Contact, in context: ModelContext) {
        guard !contact.knowsNewFormat else { return }
        contact.usesNewFormat = true
        save(context)
    }

    /// Stores edits already made to a contact (name, family, helper, number).
    static func save(_ context: ModelContext) {
        try? context.save()
        changed()
    }

    /// Gives contacts from older versions a colour, in the order they were added.
    static func assignMissingColors(in context: ModelContext) {
        let contacts = all(in: context)
        guard contacts.contains(where: { $0.colorIndex == nil }) else { return }
        for contact in contacts where contact.colorIndex == nil {
            contact.colorIndex = PersonColor.pick(for: contact, among: contacts)
        }
        try? context.save()
    }

    private static func changed() {
        RelaySync.shared.contactsChanged()
    }
}
