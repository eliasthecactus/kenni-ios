import Foundation

/// Builds the bytes that get signed in the version 2 formats. Every field is
/// length-prefixed, so two different sets of fields can never produce the same
/// message.
enum SignedMessage {
    static func build(_ context: String, _ fields: [Data]) -> Data {
        var message = Data(context.utf8)
        message.append(0)
        for field in fields {
            withUnsafeBytes(of: UInt32(field.count).bigEndian) { message.append(contentsOf: $0) }
            message.append(field)
        }
        return message
    }

    /// Whole seconds as text. Nil for values that aren't a plausible date, so a
    /// hostile payload can't crash the conversion.
    static func seconds(_ timestamp: Double) -> Data? {
        guard timestamp.isFinite, timestamp > 0, timestamp < 100_000_000_000 else { return nil }
        return Data(String(Int(timestamp)).utf8)
    }
}

enum SecureRandom {
    static func bytes(_ count: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else {
            throw IdentityError.randomFailure
        }
        return Data(bytes)
    }
}
