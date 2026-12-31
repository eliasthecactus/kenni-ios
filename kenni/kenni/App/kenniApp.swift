import SwiftUI
import SwiftData
import UIKit

@main
struct kenniApp: App {
    @UIApplicationDelegateAdaptor(PushManager.self) private var pushManager
    private let environment: AppEnvironment
    /// Set when the on-disk store couldn't be opened; the app then runs on an
    /// empty in-memory store and shows a recovery screen instead of crashing.
    private let storeError: String?

    init() {
        let schema = Schema([
            UserProfile.self,
            Contact.self,
            VerificationRecord.self,
        ])
        let container: ModelContainer
        do {
            container = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)])
            storeError = nil
        } catch {
            container = try! ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
            storeError = String(describing: error)
        }

        #if DEBUG
        DemoMode.eraseIfAsked(container: container)
        #endif
        let store = IdentityStore()
        let lock = AppLockManager()
        let business = BusinessCredentialStore()
        #if DEBUG
        if DemoMode.isActive {
            DemoMode.seed(identityStore: store, container: container)
            lock.isLocked = false
        }
        #endif
        if storeError == nil {
            LegacyDataScrubber.run(container: container)
            ContactBook.assignMissingColors(in: container.mainContext)
        }
        KenniTheme.applyToUIKit()
        // Set up here and not in a view: a notification can start the app in the
        // background, long before anything is on screen.
        RelaySync.shared.configure(container: container) {
            business.installation == nil ? store.identity : nil
        }
        PushManager.business = { business.installation }
        environment = AppEnvironment(identityStore: store, lock: lock, businessStore: business,
                                     network: NetworkMonitor(), container: container)
    }

    var body: some Scene {
        WindowGroup {
            RootView(storeError: storeError, environment: environment)
                .onChange(of: environment.businessStore.installation) {
                    pushManager.registerIfPossible()
                }
                .onChange(of: environment.identityStore.identity?.idString) {
                    pushManager.registerIfPossible()
                }
                .modifier(environment)
        }
    }
}

struct RootView: View {
    let storeError: String?
    let environment: AppEnvironment
    @Environment(IdentityStore.self) private var identityStore
    @Environment(AppRouter.self) private var router
    @Environment(AppLockManager.self) private var lock
    @Environment(BusinessCredentialStore.self) private var businessStore
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            #if DEBUG
            if DemoMode.isActive, let screen = DemoMode.screen {
                DemoScreenHost(screen: screen)
            } else {
                mainContent
            }
            #else
            mainContent
            #endif
        }
        // Nothing opens on top of the lock: questions, links and alerts wait
        // until KENNI is unlocked.
        .modifier(IncomingWindow(environment: environment, isBehindLock: isBehindLock))
        .modifier(AppLockWindow(environment: environment, isSetUp: isSetUp))
        .modifier(PINPromptWindow(environment: environment))
        .onOpenURL { url in
            if let enrollment = BusinessEnrollmentLink(url: url) {
                router.open(.businessEnrollment(token: enrollment.token))
            } else if let param = Self.exchangeBundleParam(from: url) {
                router.open(.link(param))
            }
        }
        .onChange(of: router.businessRevoked, initial: true) { _, revoked in
            guard revoked else { return }
            router.businessRevoked = false
            Task { await businessStore.handleRevocationPush() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            identityStore.retryLoadIfNeeded()
            offerManagedEnrollment()
            RelaySync.shared.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            offerManagedEnrollment()
        }
    }

    /// Before the setup is finished there is nothing to protect.
    private var isSetUp: Bool {
        storeError == nil && (businessStore.installation != nil || identityStore.isOnboarded)
    }

    private var isBehindLock: Bool { isSetUp && lock.isLocked }

    @ViewBuilder
    private var mainContent: some View {
        if let storeError {
            StoreErrorView(details: storeError)
        } else if businessStore.installation != nil {
            LockedContent { BusinessHomeView() }
                .task { UIApplication.shared.registerForRemoteNotifications() }
        } else if identityStore.isOnboarded, identityStore.identity != nil {
            LockedContent {
                if preferences.simpleMode { SimpleHomeView() } else { MainView() }
            }
            .task { UIApplication.shared.registerForRemoteNotifications() }
        } else if identityStore.isWaitingForKeychain {
            WaitingForKeychainView()
        } else {
            OnboardingFlow()
        }
    }

    /// MDM: a managed app configuration can carry the business enrollment link
    /// (`kenniBusinessEnrollment`), so fleets enroll without scanning anything.
    private func offerManagedEnrollment() {
        guard businessStore.installation == nil,
              let link = ManagedConfiguration.pendingEnrollment() else { return }
        router.open(.businessEnrollment(token: link.token))
    }

    /// Extracts the embedded identity-card parameter from an exchange link.
    /// Accepts the app's own scheme (`kenni://x?b=…`) and, as a bonus, the
    /// benavo.ch universal-link form (`https://benavo.ch/x?b=…`).
    static func exchangeBundleParam(from url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let isCustomScheme = url.scheme == IdentityBundle.urlScheme && components.host == "x"
        let isUniversalLink = components.path == "/x"
        guard isCustomScheme || isUniversalLink,
              let param = components.queryItems?.first(where: { $0.name == "b" })?.value,
              !param.isEmpty else {
            return nil
        }
        return param
    }
}

/// Managed app configuration (MDM, `com.apple.configuration.managed`).
enum ManagedConfiguration {
    private static let attemptedKey = "kenni.managedEnrollmentAttempted"

    static var values: [String: Any] {
        UserDefaults.standard.dictionary(forKey: "com.apple.configuration.managed") ?? [:]
    }

    /// The managed enrollment link, once per link (a used link would only fail again).
    static func pendingEnrollment() -> BusinessEnrollmentLink? {
        guard let raw = values["kenniBusinessEnrollment"] as? String,
              let link = BusinessEnrollmentLink(text: raw),
              UserDefaults.standard.string(forKey: attemptedKey) != link.token else { return nil }
        UserDefaults.standard.set(link.token, forKey: attemptedKey)
        return link
    }

    /// Optional representative name to set right after enrollment (`kenniAgentName`).
    static var agentName: String? {
        (values["kenniAgentName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// One-time clean-ups of data older versions stored.
enum LegacyDataScrubber {
    private static let pairwiseKey = "kenni.scrubbedPairwiseSecrets"

    @MainActor
    static func run(container: ModelContainer) {
        // Pairwise secrets are derived on demand now; drop the stored copies so
        // they no longer travel with device backups.
        guard !UserDefaults.standard.bool(forKey: pairwiseKey) else { return }
        let context = container.mainContext
        if let contacts = try? context.fetch(FetchDescriptor<Contact>()) {
            for contact in contacts where !contact.pairwiseSecret.isEmpty {
                contact.pairwiseSecret = Data()
            }
            try? context.save()
        }
        UserDefaults.standard.set(true, forKey: pairwiseKey)
    }
}
