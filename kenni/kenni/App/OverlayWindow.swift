import SwiftUI
import SwiftData
import UIKit

/// A window above the app's own one. Sheets and full-screen covers always sit
/// on top of the view that opened them, so anything that must cover those too
/// (the lock, a question that arrives during a check) needs its own window.
@MainActor
final class OverlayWindow {
    enum Level: CGFloat {
        case incoming = 1
        case lock = 2
        case pin = 3
    }

    private let level: Level
    private var window: UIWindow?

    init(_ level: Level) { self.level = level }

    var isVisible: Bool { window != nil }

    func show(_ content: some View) {
        guard window == nil, let scene = Self.scene else { return }
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = .clear
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .init(UIWindow.Level.normal.rawValue + level.rawValue)
        window.rootViewController = host
        window.makeKeyAndVisible()
        self.window = window
    }

    func hide() {
        guard let window else { return }
        window.endEditing(true)
        window.isHidden = true
        self.window = nil
        // Hand the keyboard back to whatever is on top now.
        Self.scene?.windows.filter { !$0.isHidden && $0 !== window }
            .max { $0.windowLevel < $1.windowLevel }?.makeKey()
    }

    /// Also finds the scene while it's inactive: that is when the app switcher
    /// takes its picture.
    private static var scene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
            ?? scenes.first
    }
}

/// Everything the screens expect from their surroundings, for the main window
/// and the ones above it.
struct AppEnvironment: ViewModifier {
    let identityStore: IdentityStore
    let lock: AppLockManager
    let businessStore: BusinessCredentialStore
    let network: NetworkMonitor
    let container: ModelContainer

    func body(content: Content) -> some View {
        TextSizeLimits { content }
            .environment(identityStore)
            .environment(lock)
            .environment(businessStore)
            .environment(network)
            .environment(AppRouter.shared)
            .environment(LanguageStore.shared)
            .environment(AppPreferences.shared)
            .modelContainer(container)
            .font(.kenni(17))
            .tint(.kenniInk)
    }

    /// Simple mode never goes below large text.
    private struct TextSizeLimits<Inner: View>: View {
        @ViewBuilder var content: Inner

        var body: some View {
            content.dynamicTypeSize(AppPreferences.shared.simpleMode
                                    ? .xxLarge ... .accessibility3 : .xSmall ... .accessibility5)
        }
    }
}

/// Shows what arrives from outside in its own window, once KENNI is unlocked.
struct IncomingWindow: ViewModifier {
    let environment: AppEnvironment
    let isBehindLock: Bool
    @State private var window = OverlayWindow(.incoming)

    private var isNeeded: Bool { !isBehindLock && !AppRouter.shared.incoming.isEmpty }

    func body(content: Content) -> some View {
        content.onChange(of: isNeeded, initial: true) { _, isNeeded in
            if isNeeded {
                window.show(IncomingHost().modifier(environment))
            } else {
                window.hide()
            }
        }
    }
}

private struct IncomingHost: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        if let item = router.incoming.first {
            screen(for: item)
                .id(item)
                .transition(.opacity)
                .animation(.easeOut(duration: 0.2), value: item)
        }
    }

    @ViewBuilder
    private func screen(for item: Incoming) -> some View {
        let close = { router.close(item) }
        switch item {
        case .request(let id): IncomingRequestView(requestID: id, onClose: close)
        case .outbound(let id): OutboundVerificationView(verificationID: id, onClose: close)
        case .alert(let id): FamilyAlertView(alertID: id, onClose: close)
        case .link(let bundle): AddFromLinkView(bundleParam: bundle, onClose: close)
        case .businessEnrollment(let token): BusinessEnrollmentView(token: token, onClose: close)
        }
    }
}
