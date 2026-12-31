import Foundation
import CryptoKit

enum IdentityError: Error {
    case invalidEntropy
    case randomFailure
}

/// The user's cryptographic identity. Everything derives deterministically from
/// 128-bit entropy (= the 12-word recovery phrase), so restore works fully offline.
struct KenniIdentity {
    /// The master seed. Lives in the Keychain via `SeedVault`, never leaves the device
    /// except as the recovery phrase or the optional iCloud Keychain item.
    let entropy: Data
    /// Ed25519 — signs verification requests/responses and identity bundles. The public key is the KENNI ID.
    let signingKey: Curve25519.Signing.PrivateKey
    /// X25519 — pairwise shared secrets with contacts (offline verification codes).
    let agreementKey: Curve25519.KeyAgreement.PrivateKey
    /// Symmetric key for the optional encrypted contacts backup.
    let backupKey: SymmetricKey

    init(entropy: Data) throws {
        guard entropy.count == 16 else { throw IdentityError.invalidEntropy }
        self.entropy = entropy
        self.signingKey = try Curve25519.Signing.PrivateKey(
            rawRepresentation: Self.derive("kenni/v1/id", from: entropy))
        self.agreementKey = try Curve25519.KeyAgreement.PrivateKey(
            rawRepresentation: Self.derive("kenni/v1/ka", from: entropy))
        self.backupKey = SymmetricKey(data: Self.derive("kenni/v1/backup", from: entropy))
    }

    init(mnemonic: [String]) throws {
        try self.init(entropy: BIP39.entropy(from: mnemonic))
    }

    static func generate() throws -> KenniIdentity {
        try KenniIdentity(entropy: BIP39.generateEntropy())
    }

    var mnemonic: [String] {
        (try? BIP39.mnemonic(from: entropy)) ?? []
    }

    /// The raw Ed25519 public key. This is who you are to everyone else.
    var publicKey: Data { signingKey.publicKey.rawRepresentation }

    /// Stable public identifier used for API routing (base64url of the Ed25519 public key).
    var idString: String {
        publicKey.base64URLEncodedString()
    }

    /// Human-comparable fingerprint, e.g. "R7KQ-2MXA-9F4T-WQ3D-KJ7P" (100 bits).
    var fingerprint: String {
        Self.fingerprint(of: publicKey)
    }

    /// The short "KENNI ID" a customer reads to a business, e.g. "R7KQ-2MXA-9F4T".
    /// It is the first three groups of the fingerprint.
    var kenniID: String { Self.kenniID(of: publicKey) }

    static func fingerprint(of publicKey: Data) -> String {
        groups(of: publicKey, characters: 20)
    }

    static func kenniID(of publicKey: Data) -> String {
        groups(of: publicKey, characters: 12)
    }

    /// Base32 of SHA-256(key), grouped in fours. Shorter forms are prefixes of
    /// longer ones, so older 12-character fingerprints still compare.
    private static func groups(of publicKey: Data, characters: Int) -> String {
        let digest = Data(SHA256.hash(data: publicKey))
        let encoded = Array(Base32.encode(digest.prefix(16)).prefix(characters))
        return stride(from: 0, to: characters, by: 4)
            .map { String(encoded[$0..<($0 + 4)]) }
            .joined(separator: "-")
    }

    private static func derive(_ info: String, from entropy: Data) -> Data {
        let key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: entropy),
            info: Data(info.utf8),
            outputByteCount: 32)
        return key.withUnsafeBytes { Data($0) }
    }
}

extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
