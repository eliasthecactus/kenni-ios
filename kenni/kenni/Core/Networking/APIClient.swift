import Foundation
import CryptoKit

enum APIError: Error {
    case badURL
    case http(Int, String)
    case decoding

    var statusCode: Int? {
        if case .http(let code, _) = self { return code }
        return nil
    }
}

/// Builds the signed-request envelope shared by personal and business calls:
/// "kenni/v2/{context}\n{host}\n{METHOD}\n{path}\n{timestamp}\n{nonce}\n{body}".
/// The host binds the signature to this server, the nonce makes every request
/// unique so the relay accepts it only once.
enum RequestSigner {
    static func sign(_ request: inout URLRequest, context: String, path: String, body: Data,
                     headerPrefix: String,
                     signature: (Data) throws -> Data) throws {
        let timestamp = String(Int(Date().timeIntervalSince1970))
        var bytes = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw IdentityError.randomFailure
        }
        let nonce = Data(bytes).base64URLEncodedString()
        let message = Data(
            "kenni/v2/\(context)\n\(host(of: request.url))\n\(request.httpMethod ?? "GET")\n\(path)\n\(timestamp)\n\(nonce)\n\(String(decoding: body, as: UTF8.self))".utf8)
        request.setValue(timestamp, forHTTPHeaderField: "\(headerPrefix)-Timestamp")
        request.setValue(nonce, forHTTPHeaderField: "X-Kenni-Nonce")
        request.setValue(try signature(message).base64URLEncodedString(),
                         forHTTPHeaderField: "\(headerPrefix)-Signature")
    }

    /// What URLSession sends as the Host header.
    static func host(of url: URL?) -> String {
        guard let url, let host = url.host?.lowercased() else { return "" }
        if let port = url.port { return "\(host):\(port)" }
        return host
    }
}

/// Talks to kenni-api with proof-of-key request signing (see `RequestSigner`).
struct APIClient {
    let identity: KenniIdentity

    static var baseURL: URL {
        #if DEBUG
        // Dev/simulator builds hit the dev relay by default; set the
        // "kenni.apiBaseURL" override (e.g. http://127.0.0.1:8080) to point at a
        // local server instead. Release builds always use production.
        if let override = UserDefaults.standard.string(forKey: "kenni.apiBaseURL"),
           let url = URL(string: override) {
            return url
        }
        return URL(string: "https://kenniapi-dev.benavo.ch")!
        #else
        return URL(string: "https://kenniapi.benavo.ch")!
        #endif
    }

    /// Short timeouts: every call happens while someone is waiting on a call.
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    struct VerifyStatus: Codable {
        let requestID: String
        let status: String // pending | answered | expired
        let requestPayload: String
        let responsePayload: String?
    }

    struct OutboundVerification: Codable, Identifiable {
        let id: UUID
        /// pending | confirmed | rejected | expired
        let status: String
        let business: BusinessProfile
        let representative: Representative
        let createdAt: Int
        let expiresAt: Int
    }

    struct FamilyAlert: Codable {
        let id: UUID
        let from: String
        let payload: String
        let createdAt: Int
    }

    // MARK: Endpoints

    /// `contactTokens` are hashes of the tokens our contacts present (see
    /// `ContactToken`). With `contactsOnly` the relay turns everyone else away.
    func registerDevice(apnsToken: String, contactTokens: [String], contactsOnly: Bool) async throws {
        struct Body: Encodable {
            let apnsToken: String
            let apnsEnvironment: String
            let contactTokens: [String]
            let contactsOnly: Bool
        }
        _ = try await send("POST", "/v1/devices", body: Body(
            apnsToken: apnsToken, apnsEnvironment: APNSEnvironment.current,
            contactTokens: contactTokens, contactsOnly: contactsOnly))
    }

    /// Stops pushes to this installation for this key.
    func unregisterDevice(apnsToken: String) async throws {
        _ = try await send("DELETE", "/v1/devices", body: ["apnsToken": apnsToken])
    }

    /// Erases everything the relay holds for this key (all devices, backup, blocks).
    func eraseEverything() async throws {
        _ = try await send("DELETE", "/v1/me")
    }

    func block(key: Data) async throws {
        _ = try await send("POST", "/v1/blocks", body: ["key": key.base64URLEncodedString()])
    }

    func sendVerifyRequest(_ envelope: VerifyRequestEnvelope, contactToken: Data?,
                           activityToken: String? = nil) async throws {
        var body = [
            "requestID": envelope.reqID,
            "to": envelope.to.base64URLEncodedString(),
            "payload": envelope.payloadString,
        ]
        body["contactToken"] = contactToken?.base64URLEncodedString()
        if let activityToken {
            body["activityToken"] = activityToken
            body["activityEnvironment"] = APNSEnvironment.current
        }
        _ = try await send("POST", "/v1/verify/requests", body: body)
    }

    func respond(reqID: String, payload: String) async throws {
        _ = try await send("POST", "/v1/verify/requests/\(reqID)/response",
                           body: ["payload": payload])
    }

    func status(reqID: String) async throws -> VerifyStatus {
        try decode(try await send("GET", "/v1/verify/requests/\(reqID)"))
    }

    func outboundVerification(id: UUID) async throws -> OutboundVerification {
        try decode(try await send("GET", "/v1/outbound-verifications/\(id.uuidString)"))
    }

    func answerOutbound(id: UUID, confirmed: Bool) async throws {
        _ = try await send("POST", "/v1/outbound-verifications/\(id.uuidString)/response",
                           body: ["answer": confirmed ? "confirmed" : "rejected"])
    }

    func sendFamilyAlert(id: UUID, to: Data, payload: String, contactToken: Data?) async throws {
        var body = [
            "alertID": id.uuidString,
            "to": to.base64URLEncodedString(),
            "payload": payload,
        ]
        body["contactToken"] = contactToken?.base64URLEncodedString()
        _ = try await send("POST", "/v1/alerts", body: body)
    }

    func familyAlert(id: UUID) async throws -> FamilyAlert {
        try decode(try await send("GET", "/v1/alerts/\(id.uuidString)"))
    }

    // MARK: Encrypted contact backup

    private struct Backup: Codable { let blob: String }

    func storeBackup(_ blob: String) async throws {
        _ = try await send("PUT", "/v1/backup", body: Backup(blob: blob))
    }

    /// Nil when the relay holds no backup for this key.
    func loadBackup() async throws -> String? {
        do {
            let backup: Backup = try decode(try await send("GET", "/v1/backup"))
            return backup.blob
        } catch APIError.http(404, _) {
            return nil
        }
    }

    func deleteBackup() async throws {
        _ = try await send("DELETE", "/v1/backup")
    }

    // MARK: Plumbing

    private func send(_ method: String, _ path: String) async throws -> Data {
        try await send(method, path, bodyData: nil)
    }

    private func send(_ method: String, _ path: String, body: some Encodable) async throws -> Data {
        try await send(method, path, bodyData: try JSONEncoder().encode(body))
    }

    private func send(_ method: String, _ path: String, bodyData: Data?) async throws -> Data {
        var request = URLRequest(url: Self.baseURL.appending(path: path))
        request.httpMethod = method
        if let bodyData {
            request.httpBody = bodyData
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.setValue(identity.idString, forHTTPHeaderField: "X-Kenni-Id")
        try RequestSigner.sign(&request, context: "api", path: path, body: bodyData ?? Data(),
                               headerPrefix: "X-Kenni") {
            try identity.signingKey.signature(for: $0)
        }

        let (data, response) = try await Self.session.data(for: request)
        try Self.check(response, data: data)
        return data
    }

    static func check(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw APIError.badURL }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.http(http.statusCode, String(decoding: data, as: UTF8.self))
        }
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        guard let value = try? JSONDecoder().decode(T.self, from: data) else {
            throw APIError.decoding
        }
        return value
    }
}

/// Which APNs endpoint this build's push token belongs to. App Store and
/// TestFlight builds have no embedded provisioning profile and use production;
/// Xcode and ad-hoc builds carry their `aps-environment` in the profile.
enum APNSEnvironment {
    static let current: String = {
        #if targetEnvironment(simulator)
        return "development"
        #else
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let raw = try? Data(contentsOf: url),
              let text = String(data: raw, encoding: .isoLatin1),
              let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>"),
              let plistData = String(text[start.lowerBound..<end.upperBound]).data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil)
                as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let environment = entitlements["aps-environment"] as? String else {
            return "production"
        }
        return environment == "production" ? "production" : "development"
        #endif
    }()
}
