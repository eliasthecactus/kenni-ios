import Foundation
import CryptoKit

/// Proof towards the relay that two people know each other. Both phones derive
/// it from their shared secret; the relay only ever holds hashes of it and can't
/// tell who a token belongs to.
enum ContactToken {
    private static let context = "kenni/v1/contact-token"
    static let maximum = 4096
    private static let smallestList = 16

    /// What someone holding `secret` presents to reach `recipient`. Different in
    /// each direction, because the recipient's key is part of it.
    static func token(secret: Data, recipient: Data) -> Data {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret),
                               info: Data(context.utf8) + recipient, outputByteCount: 32)
            .withUnsafeBytes { Data($0) }
    }

    static func digest(_ token: Data) -> String {
        Data(SHA256.hash(data: token)).base64URLEncodedString()
    }

    /// The list for the relay: the real hashes, filled up with stand-ins to the
    /// next power of two (at least 16) and sorted. The stand-ins come from our own
    /// key and stay the same each time, so comparing two lists doesn't reveal
    /// which entries are real.
    static func paddedDigests(_ digests: [String], identity: KenniIdentity) -> [String] {
        let real = Array(Set(digests)).sorted().prefix(maximum)
        var size = smallestList
        while size < real.count { size *= 2 }
        let fillers = (0..<(size - real.count)).map { index in
            digest(HKDF<SHA256>.deriveKey(
                inputKeyMaterial: identity.backupKey,
                info: Data("\(context)/filler/\(index)".utf8), outputByteCount: 32)
                .withUnsafeBytes { Data($0) })
        }
        return (real + fillers).sorted()
    }
}
