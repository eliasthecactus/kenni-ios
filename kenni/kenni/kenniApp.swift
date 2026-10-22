import SwiftUI
import SwiftData
import UIKit

@main
struct kenniApp: App {
    @UIApplicationDelegateAdaptor(PushManager.self) private var pushManager
    @State private var identityStore: IdentityStore
    @State private var appLock: AppLockManager
    @State private var businessStore = BusinessCredentialStore()
    @State private var router = AppRouter()
    @State private var network = NetworkMonitor()

    let sharedModelContainer: ModelContainer
    /// Set when the on-disk store couldn't be opened; the app then runs on an
    /// empty in-memory store and shows a recovery screen instead of crashing.
    let storeError: String?

    init() {
        let schema = Schema([
            UserProfile.self,
            Contact.self,
            VerificationRecord.self,
        ])
        do {
            sharedModelContainer = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)])
            storeError = nil
        } catch {
            sharedModelContainer = try! ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
            storeError = String(describing: error)
        }

        let store = IdentityStore()
        let lock = AppLockManager()
        #if DEBUG
        if DemoMode.isActive {
            DemoMode.seed(identityStore: store, container: sharedModelContainer)
            lock.isLocked = false
        }
        #endif
        if storeError == nil {
            LegacyDataScrubber.run(container: sharedModelContainer)
        }
        _identityStore = State(initialValue: store)
        _appLock = State(initialValue: lock)
    }

    var body: some Scene {
        WindowGroup {
            RootView(storeError: storeError)
                .environment(identityStore)
                .environment(appLock)
                .environment(businessStore)
                .environment(router)
                .environment(network)
                .environment(LanguageStore.shared)
                .environment(AppPreferences.shared)
                .preferredColorScheme(.dark)
                .onAppear {
                    pushManager.router = router
                    let container = sharedModelContainer
                    pushManager.context = PushContext(
                        identity: { identityStore.identity },
                        business: { businessStore.installation },
                        isContact: { key in
                            let descriptor = FetchDescriptor<Contact>(
                                predicate: #Predicate { $0.idKey == key })
                            return ((try? container.mainContext.fetchCount(descriptor)) ?? 0) > 0
                        },
                        lockMethod: { appLock.method })
                    pushManager.registerCategories()
                }
                .onChange(of: businessStore.installation) {
                    pushManager.registerPendingTokenIfPossible()
                }
                .onChange(of: identityStore.identity?.idString) {
                    pushManager.registerPendingTokenIfPossible()
                }
        }
        .modelContainer(sharedModelContainer)
    }
}

struct RootView: View {
    let storeError: String?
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
        .dynamicTypeSize(preferences.simpleMode ? .xxLarge ... .accessibility3 : .xSmall ... .accessibility5)
        .pinPromptHost()
        .onOpenURL { url in
            if let enrollment = BusinessEnrollmentLink(url: url) {
                router.businessEnrollmentLink = enrollment
                return
            }
            // kenni://x?b=<bundle> — the identity card is embedded in the link and
            // opens the app directly (no server, no website).
            if let param = Self.exchangeBundleParam(from: url) {
                router.incomingBundleParam = param
            }
        }
        // Nothing opens on top of the lock screen: requests, links and alerts
        // wait until KENNI is unlocked.
        .sheet(item: gated(\.incomingRequestID)) { requestID in
            IncomingRequestView(requestID: requestID)
                .interactiveDismissDisabled()
        }
        .sheet(item: gated(\.incomingBundleParam)) { param in
            AddFromLinkView(bundleParam: param)
        }
        .sheet(item: gated(\.outboundVerificationID)) { id in
            OutboundVerificationView(verificationID: id)
                .interactiveDismissDisabled()
        }
        .sheet(item: gated(\.familyAlertID)) { id in
            FamilyAlertView(alertID: id)
        }
        .sheet(item: gated(\.businessEnrollmentLink)) { link in
            BusinessEnrollmentView(link: link)
                .interactiveDismissDisabled()
        }
        .onChange(of: router.businessRevoked) { _, revoked in
            guard revoked else { return }
            router.businessRevoked = false
            Task { await businessStore.handleRevocationPush() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            identityStore.retryLoadIfNeeded()
            offerManagedEnrollment()
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            offerManagedEnrollment()
        }
        .task { offerManagedEnrollment() }
    }

    /// The app is behind its lock (or hasn't been set up yet, where there is
    /// nothing to protect).
    private var isBehindLock: Bool {
        (businessStore.installation != nil || identityStore.isOnboarded) && lock.isLocked
    }

    /// A router value that reads as nil while the app is locked.
    private func gated<Value: Identifiable>(_ keyPath: ReferenceWritableKeyPath<AppRouter, Value?>) -> Binding<Value?> {
        Binding(
            get: { isBehindLock ? nil : router[keyPath: keyPath] },
            set: { router[keyPath: keyPath] = $0 })
    }

    @ViewBuilder
    private var mainContent: some View {
        if let storeError {
            StoreErrorView(details: storeError)
        } else if businessStore.installation != nil {
            AppLockGate {
                BusinessHomeView()
            }
            .task {
                UIApplication.shared.registerForRemoteNotifications()
            }
        } else if identityStore.isOnboarded, identityStore.identity != nil {
            AppLockGate {
                if preferences.simpleMode { SimpleHomeView() } else { HomeView() }
            }
            .task {
                UIApplication.shared.registerForRemoteNotifications()
            }
        } else if identityStore.isWaitingForKeychain {
            WaitingForKeychainView()
        } else {
            OnboardingFlow()
        }
    }

    /// MDM: a managed app configuration can carry the business enrollment link
    /// (`kenniBusinessEnrollment`), so fleets enroll without scanning anything.
    private func offerManagedEnrollment() {
        guard businessStore.installation == nil, router.businessEnrollmentLink == nil,
              let link = ManagedConfiguration.pendingEnrollment() else { return }
        router.businessEnrollmentLink = link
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

// Lets plain String ids drive SwiftUI sheets.
extension String: @retroactive Identifiable {
    public var id: String { self }
}

extension UUID: @retroactive Identifiable {
    public var id: UUID { self }
}
