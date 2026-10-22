import Foundation
import SwiftData

/// Records a check in the history and, when it failed in a worrying way,
/// tells the family helpers.
@MainActor
enum VerificationLog {
    static func record(_ kind: VerificationKind, outcome: VerificationOutcome, contact: Contact,
                       in context: ModelContext, identity: KenniIdentity?) {
        context.insert(VerificationRecord(contactIdKey: contact.idKey, kind: kind,
                                          outcome: outcome))
        try? context.save()
        guard let identity, FamilyAlerts.shouldAlert(outcome) else { return }
        let helpers = (try? context.fetch(FetchDescriptor<Contact>()))?
            .filter { $0.receivesFailureAlerts == true } ?? []
        guard !helpers.isEmpty else { return }
        Task { await FamilyAlerts.send(about: contact, outcome: outcome, helpers: helpers,
                                       identity: identity) }
    }
}

/// Small app-wide preferences.
@MainActor
@Observable
final class AppPreferences {
    static let shared = AppPreferences()
    private static let simpleModeKey = "kenni.simpleMode"

    /// Bigger text, fewer options — for people who just want "is it really them?".
    var simpleMode: Bool {
        didSet { UserDefaults.standard.set(simpleMode, forKey: Self.simpleModeKey) }
    }

    private init() {
        simpleMode = UserDefaults.standard.bool(forKey: Self.simpleModeKey)
    }
}
