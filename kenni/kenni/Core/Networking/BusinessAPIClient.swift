import CryptoKit
import Foundation

struct BusinessProfile: Codable, Equatable, Identifiable {
    let id: UUID
    let name: String
    let logoURL: URL?
    let address: String
    let websiteURL: URL?
}

/// Who is acting for the business: the enrolled device and, if set, the person using it.
struct Representative: Codable, Equatable {
    let deviceLabel: String
    let agentName: String?

    var displayName: String {
        if let agentName, !agentName.isEmpty { return "\(agentName) · \(deviceLabel)" }
        return deviceLabel
    }
}

/// A successful PIN check: the business plus who issued the PIN.
struct BusinessVerification: Codable, Equatable {
    let id: UUID
    let name: String
    let logoURL: URL?
    let address: String
    let websiteURL: URL?
    let representative: Representative?

    var business: BusinessProfile {
        BusinessProfile(id: id, name: name, logoURL: logoURL, address: address,
                        websiteURL: websiteURL)
    }
}

struct ClaimedBusinessDevice: Codable {
    let deviceID: UUID
    let deviceLabel: String
    let business: BusinessProfile
}

struct BusinessDeviceStatus: Codable {
    let deviceID: UUID
    let deviceLabel: String
    /// active | suspended | revoked
    let status: String
    let revokedAt: Int?
    let agentName: String?
    let business: BusinessProfile
}

struct IssuedBusinessPIN: Codable, Equatable {
    let pin: String
    let expiresAt: Int
}

struct BusinessPINStatus: Codable {
    /// none | pending | redeemed | expired
    let status: String
    let expiresAt: Int?
    let redeemedAt: Int?
}

struct OutboundStatus: Codable, Equatable {
    let id: UUID
    /// pending | confirmed | rejected | expired
    let status: String
    let expiresAt: Int
    let respondedAt: Int?
}

struct BusinessEnrollmentLink: Equatable, Identifiable {
    let token: String
    var id: String { token }

    init?(url: URL) {
        guard url.scheme == "kenni", url.host == "business", url.path == "/enroll",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let token = components.queryItems?.first(where: { $0.name == "token" })?.value,
              token.count <= 200,
              token.split(separator: ".", maxSplits: 1).count == 2 else { return nil }
        self.token = token
    }

    init?(text: String) {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        self.init(url: url)
    }
}

struct BusinessAPIClient {
    let deviceID: UUID
    let signingKey: Curve25519.Signing.PrivateKey

    private struct ClaimBody: Codable {
        let token: String
        let publicKey: String
        let signature: String
    }

    private struct APNSBody: Codable {
        let apnsToken: String
        let apnsEnvironment: String
    }
    private struct PINBody: Codable { let pin: String }
    private struct AgentBody: Codable { let agentName: String? }
    private struct OutboundBody: Codable { let customerID: String }

    static func claim(token: String, signingKey: Curve25519.Signing.PrivateKey) async throws -> ClaimedBusinessDevice {
        let publicKey = signingKey.publicKey.rawRepresentation.base64URLEncodedString()
        let message = Data("kenni/v1/business-enrollment\n\(token)\n\(publicKey)".utf8)
        let signature = try signingKey.signature(for: message).base64URLEncodedString()
        let body = try JSONEncoder().encode(ClaimBody(
            token: token, publicKey: publicKey, signature: signature))
        let data = try await unsignedRequest(
            method: "POST", path: "/v1/business-device-invitations/claim", body: body)
        return try decode(data)
    }

    func status() async throws -> BusinessDeviceStatus {
        try Self.decode(try await signedRequest(method: "GET", path: "/v1/business-devices/me"))
    }

    func registerAPNSToken(_ token: String) async throws {
        let body = try JSONEncoder().encode(APNSBody(apnsToken: token,
                                                     apnsEnvironment: APNSEnvironment.current))
        _ = try await signedRequest(
            method: "PUT", path: "/v1/business-devices/apns-token", body: body)
    }

    func setAgentName(_ name: String?) async throws {
        let body = try JSONEncoder().encode(AgentBody(agentName: name))
        _ = try await signedRequest(method: "PUT", path: "/v1/business-devices/agent", body: body)
    }

    func issueVerificationPIN() async throws -> IssuedBusinessPIN {
        try Self.decode(try await signedRequest(
            method: "POST", path: "/v1/business-devices/verification-pins"))
    }

    func currentPINStatus() async throws -> BusinessPINStatus {
        try Self.decode(try await signedRequest(
            method: "GET", path: "/v1/business-devices/verification-pins/current"))
    }

    func sendOutboundVerification(customerID: String) async throws -> OutboundStatus {
        let body = try JSONEncoder().encode(OutboundBody(customerID: customerID))
        return try Self.decode(try await signedRequest(
            method: "POST", path: "/v1/business-devices/outbound-verifications", body: body))
    }

    func outboundStatus(id: UUID) async throws -> OutboundStatus {
        try Self.decode(try await signedRequest(
            method: "GET", path: "/v1/business-devices/outbound-verifications/\(id.uuidString)"))
    }

    static func verifyBusiness(pin: String) async throws -> BusinessVerification {
        let body = try JSONEncoder().encode(PINBody(pin: pin))
        return try decode(try await unsignedRequest(
            method: "POST", path: "/v1/business-verifications/verify", body: body))
    }

    private func signedRequest(method: String, path: String,
                               body: Data = Data()) async throws -> Data {
        var request = URLRequest(url: APIClient.baseURL.appending(path: path))
        request.httpMethod = method
        if !body.isEmpty {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.setValue(deviceID.uuidString, forHTTPHeaderField: "X-Kenni-Business-Device")
        try RequestSigner.sign(&request, context: "business-device", path: path, body: body,
                               headerPrefix: "X-Kenni-Business") {
            try signingKey.signature(for: $0)
        }
        let (data, response) = try await APIClient.session.data(for: request)
        try APIClient.check(response, data: data)
        return data
    }

    private static func unsignedRequest(method: String, path: String,
                                        body: Data) async throws -> Data {
        var request = URLRequest(url: APIClient.baseURL.appending(path: path))
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await APIClient.session.data(for: request)
        try APIClient.check(response, data: data)
        return data
    }

    private static func decode<T: Decodable>(_ data: Data) throws -> T {
        guard let value = try? JSONDecoder().decode(T.self, from: data) else {
            throw APIError.decoding
        }
        return value
    }
}
