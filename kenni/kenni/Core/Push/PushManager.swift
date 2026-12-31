import Foundation
import UIKit
import UserNotifications
import Observation
import os

/// Client-side push diagnostics, persisted so the hidden Settings debug screen
/// can read them. Everything here is this device's own data (its APNs token and
/// last registration result), nothing that comes from the server.
enum PushDebug {
    private static let tokenKey = "kenni.debug.apnsToken"
    private static let statusKey = "kenni.debug.registration"

    static var token: String? { UserDefaults.standard.string(forKey: tokenKey) }
    static var status: String? { UserDefaults.standard.string(forKey: statusKey) }

    static func setToken(_ token: String) {
        UserDefaults.standard.set(token, forKey: tokenKey)
    }
    static func setStatus(_ status: String) {
        UserDefaults.standard.set("\(status), \(Date().formatted(date: .abbreviated, time: .shortened))",
                                  forKey: statusKey)
    }
}

@MainActor
final class PushManager: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Set in `kenniApp`. A company device registers with its own key.
    static var business: () -> BusinessInstallation? = { nil }

    private let logger = Logger(subsystem: "ch.benavo.kenni", category: "push")

    /// The token can arrive before onboarding is finished: keep it, and register
    /// as soon as there is an identity.
    private var token: String?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Earlier versions had "Yes, it's me" buttons on the notification itself.
        // It can't say who is asking, so that would be signing blindly.
        UNUserNotificationCenter.current().setNotificationCategories([])
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        self.token = token
        PushDebug.setToken(token)
        registerIfPossible()
    }

    func registerIfPossible() {
        guard let token else { return }
        guard let client = Self.business()?.client else {
            RelaySync.shared.pushTokenChanged(token)
            return
        }
        Task {
            do {
                try await client.registerAPNSToken(token)
                PushDebug.setStatus("Business device registered ✓")
            } catch {
                PushDebug.setStatus("Failed: \(error.localizedDescription)")
            }
        }
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Expected without the push entitlement; everything else still works.
        logger.warning("APNs registration failed: \(error.localizedDescription)")
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        await route(response.notification)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await route(notification)
        // The answer to our own question shows up on the waiting screen.
        let kind = notification.request.content.userInfo["kind"] as? String
        return kind == "response" ? [] : [.banner, .sound]
    }

    nonisolated private func route(_ notification: UNNotification) async {
        let userInfo = notification.request.content.userInfo
        let kind = userInfo["kind"] as? String
        let id = (userInfo["id"] as? String) ?? (userInfo["requestID"] as? String)
        await MainActor.run { Self.route(kind: kind, id: id) }
    }

    static func route(kind: String?, id: String?) {
        let router = AppRouter.shared
        switch (kind, id) {
        case ("businessRevoked", _):
            router.businessRevoked = true
        case ("request", let id?):
            router.open(.request(id))
        case ("response", let id?):
            router.answeredRequestID = id
        case ("businessOutbound", let id?):
            if let id = UUID(uuidString: id) { router.open(.outbound(id)) }
        case ("alert", let id?):
            if let id = UUID(uuidString: id) { router.open(.alert(id)) }
        default:
            break
        }
    }
}
