import Foundation
import Observation
import SwiftData
import os

/// Keeps the relay in step with this phone: its push token, the list of contact
/// tokens it accepts, and the encrypted contact backup if it's turned on.
@MainActor
@Observable
final class RelaySync {
    static let shared = RelaySync()

    enum BackupState: Equatable {
        case off
        case saving
        case saved(Date)
        case failed
    }

    private static let backupKey = "kenni.backup.enabled"
    private static let backupDateKey = "kenni.backup.date"
    private static let offeredKey = "kenni.backup.offered"

    private(set) var backupState: BackupState = .off
    private(set) var isBackupEnabled: Bool
    /// Existing users are asked once whether they want the backup.
    private(set) var hasOfferedBackup: Bool

    @ObservationIgnored private let logger = Logger(subsystem: "ch.benavo.kenni", category: "sync")
    @ObservationIgnored private var identity: () -> KenniIdentity? = { nil }
    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var pushToken: String?
    @ObservationIgnored private var pending: Task<Void, Never>?

    private init() {
        let defaults = UserDefaults.standard
        isBackupEnabled = defaults.bool(forKey: Self.backupKey)
        hasOfferedBackup = defaults.bool(forKey: Self.offeredKey)
        if isBackupEnabled {
            backupState = (defaults.object(forKey: Self.backupDateKey) as? Date).map { .saved($0) } ?? .failed
        }
    }

    func configure(container: ModelContainer, identity: @escaping () -> KenniIdentity?) {
        self.container = container
        self.identity = identity
    }

    // MARK: Triggers

    func pushTokenChanged(_ token: String) {
        pushToken = token
        schedule(after: .zero)
    }

    func contactsChanged() {
        // Several edits in a row (scan, name, seal) become one round trip.
        schedule(after: .seconds(1))
    }

    /// The identity became available, or the app came to the front.
    func refresh() {
        schedule(after: .zero)
    }

    private func schedule(after delay: Duration) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.registerDevice()
            guard !Task.isCancelled else { return }
            await self?.uploadBackupIfEnabled()
        }
    }

    // MARK: Device and contact tokens

    func registerDevice() async {
        guard let token = pushToken ?? PushDebug.token, let container, let identity = identity()
        else { return }
        do {
            try await Self.register(token, contacts: ContactBook.all(in: container.mainContext),
                                    identity: identity)
            PushDebug.setStatus("Registered ✓")
        } catch {
            PushDebug.setStatus("Failed: \(error.localizedDescription)")
            logger.error("device registration failed: \(error)")
        }
    }

    static func register(_ token: String, contacts: [Contact], identity: KenniIdentity) async throws {
        try await APIClient(identity: identity).registerDevice(
            apnsToken: token,
            contactTokens: expectedTokens(from: contacts, identity: identity),
            contactsOnly: canTurnStrangersAway(contacts))
    }

    /// Hashes of the tokens our contacts present when they want to reach us.
    static func expectedTokens(from contacts: [Contact], identity: KenniIdentity) -> [String] {
        let ownKey = identity.publicKey
        let digests = contacts.compactMap { contact -> String? in
            guard let secret = try? contact.pairwiseSecret(with: identity) else { return nil }
            return ContactToken.digest(ContactToken.token(secret: secret, recipient: ownKey))
        }
        return ContactToken.paddedDigests(digests, identity: identity)
    }

    /// Only once every contact is known to send a token. Until then a contact on
    /// KENNI 1.0 would be turned away too.
    static func canTurnStrangersAway(_ contacts: [Contact]) -> Bool {
        !contacts.isEmpty && contacts.allSatisfy(\.knowsNewFormat)
    }

    // MARK: Backup

    /// Turns the backup on. People who are only in an existing backup, for
    /// example from your other phone, are added here first.
    @discardableResult
    func enableBackup() async -> RestoreResult {
        guard let identity = identity() else { return .failed }
        let result = await restoreBackup(identity: identity)
        if result == .none { markBackupEnabled() }
        return result
    }

    func disableBackup() {
        isBackupEnabled = false
        backupState = .off
        UserDefaults.standard.set(false, forKey: Self.backupKey)
        UserDefaults.standard.removeObject(forKey: Self.backupDateKey)
        dismissBackupOffer()
        guard let identity = identity() else { return }
        Task { try? await APIClient(identity: identity).deleteBackup() }
    }

    /// For a new identity: nothing to restore, just start backing up.
    func markBackupEnabled() {
        isBackupEnabled = true
        UserDefaults.standard.set(true, forKey: Self.backupKey)
        dismissBackupOffer()
        schedule(after: .zero)
    }

    func dismissBackupOffer() {
        hasOfferedBackup = true
        UserDefaults.standard.set(true, forKey: Self.offeredKey)
    }

    /// Forgets the settings after a reset. The relay's copy goes with
    /// `eraseEverything` when everything is wiped.
    func reset() {
        pending?.cancel()
        isBackupEnabled = false
        hasOfferedBackup = false
        backupState = .off
        for key in [Self.backupKey, Self.backupDateKey, Self.offeredKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private func uploadBackupIfEnabled() async {
        guard isBackupEnabled, let container, let identity = identity() else { return }
        backupState = .saving
        let api = APIClient(identity: identity)
        do {
            // Read first: another phone with the same identity may know people we don't.
            // If it can't be read (say, from a newer version), leave it alone.
            let stored = try await api.loadBackup()
                .map { try ContactBackup(sealed: $0, key: identity.backupKey) }
            let local = ContactBook.all(in: container.mainContext).map(ContactBackup.Entry.init)
            let entries = ContactBackup.merged(local: local, stored: stored?.contacts ?? [],
                                               removed: ContactBackup.removed)
            guard !Task.isCancelled, isBackupEnabled else { return }
            if stored?.contacts != entries {
                try await api.storeBackup(
                    ContactBackup(contacts: entries).sealed(with: identity.backupKey))
            }
            backupState = .saved(.now)
            UserDefaults.standard.set(Date.now, forKey: Self.backupDateKey)
        } catch {
            guard !Task.isCancelled else { return }
            backupState = .failed
            logger.error("contact backup failed: \(error)")
        }
    }

    enum RestoreResult: Equatable {
        case restored(Int)
        case none
        case failed
    }

    /// Brings people back after restoring an identity on a new phone.
    func restoreBackup(identity: KenniIdentity) async -> RestoreResult {
        guard let container else { return .failed }
        do {
            guard let blob = try await APIClient(identity: identity).loadBackup() else { return .none }
            let backup = try ContactBackup(sealed: blob, key: identity.backupKey)
            let count = try backup.restore(into: container.mainContext)
            backupState = .saved(backup.savedAt)
            markBackupEnabled()
            return .restored(count)
        } catch {
            logger.error("restoring the contact backup failed: \(error)")
            return .failed
        }
    }
}
