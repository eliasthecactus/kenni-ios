import Foundation
import LocalAuthentication
import CryptoKit
import CommonCrypto
import Security
import Observation

/// App lock: Face ID / Touch ID (with system passcode fallback) via LocalAuthentication.
/// If the device has neither biometrics nor a passcode, a 6-digit KENNI PIN
/// (PBKDF2 in the Keychain) takes over.
///
/// `authenticate(reason:)` is the one gate for anything done in the user's name
/// (signing, showing the recovery phrase, changing the lock, resetting): it
/// uses whichever method is configured, so PIN-only devices work everywhere.
@MainActor
@Observable
final class AppLockManager {
    enum Method: String {
        case deviceAuth // Face ID / Touch ID / device passcode
        case pin        // custom KENNI PIN
    }

    /// A pending PIN prompt, shown by `PINPromptWindow` on top of everything.
    struct PINPrompt: Identifiable {
        let id = UUID()
        let reason: String
        fileprivate let resume: (Bool) -> Void
    }

    private static let methodKey = "kenni.applock.method"
    private static let pinService = "ch.benavo.kenni.applock"
    private static let pinAccount = "pin"
    private static let failuresKey = "kenni.applock.failures"
    private static let lockoutKey = "kenni.applock.lockoutUntil"

    var isLocked = true
    private(set) var lastAuthError: String?
    private(set) var pinPrompt: PINPrompt?
    /// The system's Face ID sheet is up. It makes the app inactive for a moment,
    /// which must not look like leaving it.
    private(set) var isAskingSystem = false

    var method: Method? {
        get { UserDefaults.standard.string(forKey: Self.methodKey).flatMap(Method.init) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: Self.methodKey) }
    }

    /// True when the device offers biometrics or a passcode.
    var deviceAuthAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    var biometryType: LABiometryType {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        return context.biometryType
    }

    /// Confirms the owner is present, with the configured method. Unlocks the app
    /// on success.
    func authenticate(reason: String) async -> Bool {
        if method == .pin {
            // One prompt at a time: a second one would replace the first, and
            // whoever waits for that would never get an answer.
            guard pinPrompt == nil else { return false }
            return await withCheckedContinuation { continuation in
                pinPrompt = PINPrompt(reason: reason) { [weak self] ok in
                    self?.pinPrompt = nil
                    continuation.resume(returning: ok)
                }
            }
        }
        return await unlockWithDeviceAuth(reason: reason)
    }

    func unlockWithDeviceAuth(reason: String) async -> Bool {
        let context = LAContext()
        isAskingSystem = true
        defer { isAskingSystem = false }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                      localizedReason: reason)
            if ok { isLocked = false; lastAuthError = nil }
            return ok
        } catch {
            lastAuthError = error.localizedDescription
            return false
        }
    }

    /// Resolves the current PIN prompt (called by `PINPromptWindow`).
    func finishPINPrompt(with pin: String?) -> PINResult {
        guard let prompt = pinPrompt else { return .failed }
        guard let pin else {
            prompt.resume(false)
            return .failed
        }
        let result = verifyPIN(pin)
        if result == .accepted { prompt.resume(true) }
        return result
    }

    // MARK: PIN

    enum PINResult: Equatable {
        case accepted
        case failed
        /// Too many wrong PINs; try again after this date.
        case lockedOut(until: Date)
    }

    func setPIN(_ pin: String) throws {
        var salt = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, salt.count, &salt) == errSecSuccess else {
            throw SeedVaultError.keychain(errSecParam)
        }
        let digest = Self.hash(pin: pin, salt: Data(salt))
        try Self.storePinRecord(Data(salt) + digest)
        resetFailures()
        method = .pin
    }

    /// Wrong PINs back off: five free tries, then 30 s, 1 min, 5 min, 15 min, 1 h.
    var lockoutUntil: Date? {
        let until = Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: Self.lockoutKey))
        return until > Date() ? until : nil
    }

    func verifyPIN(_ pin: String) -> PINResult {
        if let lockoutUntil { return .lockedOut(until: lockoutUntil) }
        guard let record = Self.loadPinRecord(), record.count == 16 + 32 else { return .failed }
        let salt = record.prefix(16)
        let stored = Data(record.dropFirst(16))
        guard Self.constantTimeEqual(Self.hash(pin: pin, salt: salt), stored) else {
            return registerFailure()
        }
        resetFailures()
        isLocked = false
        lastAuthError = nil
        return .accepted
    }

    private func registerFailure() -> PINResult {
        let failures = UserDefaults.standard.integer(forKey: Self.failuresKey) + 1
        UserDefaults.standard.set(failures, forKey: Self.failuresKey)
        let delays: [TimeInterval] = [30, 60, 300, 900, 3_600]
        guard failures >= 5 else { return .failed }
        let delay = delays[min(failures - 5, delays.count - 1)]
        let until = Date().addingTimeInterval(delay)
        UserDefaults.standard.set(until.timeIntervalSince1970, forKey: Self.lockoutKey)
        return .lockedOut(until: until)
    }

    private func resetFailures() {
        UserDefaults.standard.removeObject(forKey: Self.failuresKey)
        UserDefaults.standard.removeObject(forKey: Self.lockoutKey)
    }

    func lock() { isLocked = true }

    /// Switches the lock to Face ID / Touch ID / device passcode after confirming
    /// it actually works, and forgets any stored PIN. Returns false if the user
    /// cancels or device auth isn't available.
    func switchToDeviceAuth(reason: String) async -> Bool {
        guard deviceAuthAvailable else { return false }
        let context = LAContext()
        let ok = (try? await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                    localizedReason: reason)) ?? false
        guard ok else { return false }
        Self.deletePinRecord()
        method = .deviceAuth
        return true
    }

    /// Removes the stored PIN (used when switching to device auth).
    func clearPIN() { Self.deletePinRecord() }

    private static func deletePinRecord() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: pinService,
            kSecAttrAccount as String: pinAccount,
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// PBKDF2-HMAC-SHA256. A slow KDF so that, even if the (device-only) Keychain
    /// blob is ever extracted, brute-forcing a 6-digit PIN is expensive rather than
    /// instant. The PIN only gates the UI — the seed itself is separately protected
    /// by the Keychain — but defense in depth is cheap here.
    private static let pbkdf2Rounds: UInt32 = 210_000

    private static func hash(pin: String, salt: Data) -> Data {
        var derived = [UInt8](repeating: 0, count: 32)
        let pinBytes = Array(pin.utf8)
        let saltBytes = Array(salt)
        _ = saltBytes.withUnsafeBufferPointer { saltPtr in
            derived.withUnsafeMutableBufferPointer { outPtr in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    pin, pinBytes.count,
                    saltPtr.baseAddress, saltBytes.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    pbkdf2Rounds,
                    outPtr.baseAddress, outPtr.count)
            }
        }
        return Data(derived)
    }

    /// Length-independent, value-constant-time comparison.
    private static func constantTimeEqual(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for (x, y) in zip(a, b) { diff |= x ^ y }
        return diff == 0
    }

    private static func storePinRecord(_ data: Data) throws {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: pinService,
            kSecAttrAccount as String: pinAccount,
        ]
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(base as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(base.merging(update) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw SeedVaultError.keychain(status) }
    }

    private static func loadPinRecord() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: pinService,
            kSecAttrAccount as String: pinAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
}

/// Device-owner check for flows outside the app lock (e.g. restoring an identity
/// that is already in this phone's Keychain during onboarding). Passes when the
/// phone has no passcode at all — there is nothing to check against then.
enum DeviceOwner {
    static func confirm(reason: String) async -> Bool {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return true }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                  localizedReason: reason)) ?? false
    }
}
