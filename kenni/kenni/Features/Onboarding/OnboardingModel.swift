import Foundation
import Observation

enum OnboardingStep: Hashable {
    case story
    case backup
    case phrase
    case confirmPhrase
    case restore
    case lockSetup
    case profile
    case notifications
    case done
}

/// Drives the onboarding NavigationStack. The backup choice is made *before*
/// any key is written, so nothing ever syncs without asking:
/// new:     story → backup → phrase → confirm → lock → profile → notifications → done
/// restore: restore → backup → lock → profile → notifications → done
@Observable
final class OnboardingModel {
    var path: [OnboardingStep] = []
    var draft: KenniIdentity?
    /// The key, in the user's own iCloud Keychain.
    var iCloudBackup = true
    /// The contacts, encrypted, on the KENNI server.
    var contactBackup = true
    var isRestore = false
    var name = ""

    func startNew() {
        // Going back and forth must not swap a phrase that's already on paper.
        if isRestore || draft == nil {
            guard let identity = try? KenniIdentity.generate() else { return }
            draft = identity
            iCloudBackup = true
        }
        isRestore = false
        path.append(.backup)
    }

    func startRestore() {
        isRestore = true
        path.append(.restore)
    }

    func restored(identity: KenniIdentity, record: StoredIdentity? = nil, fromICloud: Bool) {
        draft = identity
        if let record { name = record.name }
        iCloudBackup = fromICloud || SeedVault.isICloudEnabled(id: identity.idString)
        path.append(.backup)
    }

    /// New users still need to see their phrase; returning users go straight to
    /// setting up the lock.
    func backupChosen() {
        path.append(isRestore ? .lockSetup : .phrase)
    }

    func phraseConfirmed() { path.append(.lockSetup) }
    func lockConfigured() { path.append(.profile) }
    func profileDone() { path.append(.notifications) }
    func notificationsDone() { path.append(.done) }
}
