import Foundation
import UIKit
import UserNotifications
import Observation
import os

/// Client-side push diagnostics, persisted so the hidden Settings debug screen
/// can read them. Everything here is this device's own data (its APNs token and
/// last registration result) — nothing that comes from the server.
enum PushDebug {
    private static let tokenKey = "kenni.debug.apnsToken"
    private static let statusKey = "kenni.debug.registration"

    static var token: String? { UserDefaults.standard.string(forKey: tokenKey) }
    static var status: String? { UserDefaults.standard.string(forKey: statusKey) }

    static func setToken(_ token: String) {
        UserDefaults.standard.set(token, forKey: tokenKey)
    }
    static func setStatus(_ status: String) {
        UserDefaults.standard.set("\(status) — \(Date().formatted(date: .abbreviated, time: .shortened))",
                                  forKey: statusKey)
    }
}

/// App-wide navigation triggers coming from outside SwiftUI (pushes, links).
@MainActor
@Observable
final class AppRouter {
    /// Set when a verification push arrives — RootView presents the incoming screen.
    var incomingRequestID: String?
    /// The answer to one of *our* requests arrived — the waiting screen fetches it now.
    var answeredRequestID: String?
    /// Set when a kenni://x?b=<bundle> link opens the app. The identity card
    /// rides inside the link, so opening it needs no server.
    var incomingBundleParam: String?
    var businessEnrollmentLink: BusinessEnrollmentLink?
    var businessRevoked = false
    /// A business is contacting us (outbound verification).
    var outboundVerificationID: UUID?
    /// A family member's check failed.
    var familyAlertID: UUID?
}

/// What the push handler needs from the rest of the app, wired up in `kenniApp`.
@MainActor
struct PushContext {
    var identity: () -> KenniIdentity?
    var business: () -> BusinessInstallation?
    var isContact: (Data) -> Bool
    var lockMethod: () -> AppLockManager.Method?
}

@MainActor
final class PushManager: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let verifyCategory = "KENNI_VERIFY_REQUEST"
    static let outboundCategory = "KENNI_BUSINESS_OUTBOUND"
    private static let yesAction = "KENNI_YES"
    private static let noAction = "KENNI_NO"

    private let logger = Logger(subsystem: "ch.benavo.kenni", category: "push")

    var router: AppRouter?
    var context: PushContext? {
        didSet { registerPendingTokenIfPossible() }
    }

    /// The token can arrive before the identity is wired up (or before onboarding
    /// finishes) — keep it and retry whenever either side becomes ready.
    private var pendingToken: String?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        registerCategories()
        NotificationCenter.default.addObserver(
            forName: .kenniLockMethodChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.registerCategories() }
        }
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        pendingToken = token
        PushDebug.setToken(token)
        registerPendingTokenIfPossible()
    }

    func registerPendingTokenIfPossible() {
        guard let token = pendingToken, let context else { return }
        if let client = context.business()?.client {
            Task {
                do {
                    try await client.registerAPNSToken(token)
                    PushDebug.setStatus("Business device registered ✓")
                } catch {
                    PushDebug.setStatus("Failed: \(error.localizedDescription)")
                }
            }
            return
        }
        guard let identity = context.identity() else { return }
        Task {
            do {
                try await APIClient(identity: identity).registerDevice(apnsToken: token)
                PushDebug.setStatus("Registered ✓")
                logger.info("device token registered with relay")
            } catch {
                PushDebug.setStatus("Failed: \(error.localizedDescription)")
                logger.error("device registration failed: \(error)")
            }
        }
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Expected without the push entitlement — everything else still works.
        logger.warning("APNs registration failed: \(error.localizedDescription)")
    }

    // MARK: Notification actions

    /// "Yes, it's me" / "No" right on the notification. They need the phone to be
    /// unlocked (Face ID / passcode). On PIN-only phones there is no device lock
    /// to rely on, so the actions open KENNI and ask for the PIN there.
    func registerCategories() {
        let signsInBackground = context?.lockMethod() != .pin
        let confirmOptions: UNNotificationActionOptions = signsInBackground
            ? [.authenticationRequired] : [.foreground]
        let denyOptions: UNNotificationActionOptions = signsInBackground
            ? [.authenticationRequired, .destructive] : [.foreground, .destructive]
        let verify = UNNotificationCategory(
            identifier: Self.verifyCategory,
            actions: [
                UNNotificationAction(identifier: Self.yesAction, title: L("Yes, it's me"),
                                     options: confirmOptions,
                                     icon: UNNotificationActionIcon(systemImageName: "checkmark.circle")),
                UNNotificationAction(identifier: Self.noAction, title: L("No, that's not me"),
                                     options: denyOptions,
                                     icon: UNNotificationActionIcon(systemImageName: "xmark.octagon")),
            ],
            intentIdentifiers: [])
        let outbound = UNNotificationCategory(
            identifier: Self.outboundCategory,
            actions: [
                UNNotificationAction(identifier: Self.yesAction, title: L("Yes, we're in contact"),
                                     options: confirmOptions),
                UNNotificationAction(identifier: Self.noAction, title: L("I don't know this"),
                                     options: denyOptions),
            ],
            intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([verify, outbound])
    }

    // Tapping the notification (or one of its actions) routes to the request.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let userInfo = response.notification.request.content.userInfo
        let kind = userInfo["kind"] as? String
        let id = (userInfo["id"] as? String) ?? (userInfo["requestID"] as? String)
        let action = response.actionIdentifier
        await MainActor.run {
            if action == Self.yesAction || action == Self.noAction, let id {
                Task { await self.answerFromNotification(kind: kind, id: id,
                                                         confirmed: action == Self.yesAction) }
            } else {
                self.route(kind: kind, id: id)
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let userInfo = notification.request.content.userInfo
        let kind = userInfo["kind"] as? String
        let id = (userInfo["id"] as? String) ?? (userInfo["requestID"] as? String)
        await MainActor.run { self.route(kind: kind, id: id) }
        // Our own answer arriving while the waiting screen is open needs no banner.
        return kind == "response" ? [] : [.banner, .sound]
    }

    private func route(kind: String?, id: String?) {
        switch kind {
        case "businessRevoked":
            router?.businessRevoked = true
        case "request":
            router?.incomingRequestID = id
        case "response":
            router?.answeredRequestID = id
        case "businessOutbound":
            router?.outboundVerificationID = id.flatMap(UUID.init(uuidString:))
        case "alert":
            router?.familyAlertID = id.flatMap(UUID.init(uuidString:))
        default:
            break
        }
    }

    /// Answers without opening the app — only for people in your contacts, and
    /// only when the device lock just confirmed it's you.
    private func answerFromNotification(kind: String?, id: String, confirmed: Bool) async {
        guard let context, context.lockMethod() != .pin, let identity = context.identity() else {
            route(kind: kind, id: id)
            return
        }
        do {
            switch kind {
            case "request":
                let envelope = try await IncomingRequests.load(requestID: id, identity: identity)
                guard context.isContact(envelope.from) else {
                    route(kind: kind, id: id)
                    return
                }
                try await IncomingRequests.answer(envelope, confirmed: confirmed, identity: identity)
                notify(confirmed ? L("Confirmed — signed by your key")
                                 : L("Alarm sent — they've been warned"))
            case "businessOutbound":
                guard let uuid = UUID(uuidString: id) else { return }
                try await APIClient(identity: identity).answerOutbound(id: uuid, confirmed: confirmed)
                notify(confirmed ? L("Thanks — the business sees your confirmation.")
                                 : L("The business was told you don't know this."))
            default:
                route(kind: kind, id: id)
            }
        } catch IncomingRequests.Failure.expired {
            notify(L("This request expired"))
        } catch {
            notify(L("Couldn't answer from the notification. Open KENNI to try again."))
        }
    }

    private func notify(_ text: String) {
        let content = UNMutableNotificationContent()
        content.title = "KENNI"
        content.body = text
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content,
                                            trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
