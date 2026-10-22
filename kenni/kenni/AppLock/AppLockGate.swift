import SwiftUI
import UIKit

/// Wraps the main app content and blocks it behind Face ID / PIN.
/// Locks again when the app goes to background; re-prompts automatically on return.
/// While the app isn't active (app switcher, Control Center) a cover hides the
/// content so contacts never show up in the switcher snapshot.
struct AppLockGate<Content: View>: View {
    @Environment(AppLockManager.self) private var lock
    @Environment(\.scenePhase) private var scenePhase
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            content
                .accessibilityHidden(lock.isLocked)
            if lock.isLocked {
                LockScreen()
                    .transition(.opacity)
            } else if scenePhase != .active {
                PrivacyCover()
            }
        }
        .animation(.easeOut(duration: 0.2), value: lock.isLocked)
        .onChange(of: scenePhase) { _, phase in
            // Lock when leaving; the LockScreen re-prompts itself on the way back.
            if phase == .background { lock.lock() }
        }
    }
}

private struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Color.kenniBackground.ignoresSafeArea()
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 56, weight: .semibold))
                .foregroundStyle(KenniGradient.primary)
                .accessibilityHidden(true)
        }
    }
}

struct LockScreen: View {
    @Environment(AppLockManager.self) private var lock
    @Environment(\.scenePhase) private var scenePhase
    @State private var showRetry = false
    @State private var isPrompting = false

    var body: some View {
        ZStack {
            Color.kenniBackground.ignoresSafeArea()
            VStack(spacing: 28) {
                Spacer()
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 56, weight: .semibold))
                    .foregroundStyle(KenniGradient.primary)
                    .accessibilityHidden(true)
                Text("KENNI")
                    .font(.largeTitle.bold())
                    .tracking(4)

                if lock.method == .pin {
                    PINEntry(title: L("Enter your KENNI PIN")) { pin in
                        lock.verifyPIN(pin)
                    }
                } else if showRetry {
                    // Only appears if the automatic prompt was cancelled or failed.
                    Button {
                        Task { await unlock() }
                    } label: {
                        Label(L("Unlock"), systemImage: "faceid")
                    }
                    .buttonStyle(KenniPrimaryButtonStyle())
                    .frame(maxWidth: 220)
                }
                Spacer()
                Spacer()
            }
            .padding()
        }
        // Fires on first appearance (cold launch)…
        .task { await unlock() }
        // …and every time the app comes back to the foreground while still locked.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, lock.isLocked {
                Task { await unlock() }
            }
        }
    }

    private func unlock() async {
        guard lock.method != .pin, lock.isLocked, !isPrompting else { return }
        isPrompting = true
        defer { isPrompting = false }
        let ok = await lock.unlockWithDeviceAuth(reason: L("Unlock KENNI"))
        // If the sheet was dismissed/cancelled, surface a button to try again.
        if !ok { showRetry = true }
    }
}

/// Six-digit PIN field with wrong-PIN feedback and lockout countdown.
struct PINEntry: View {
    let title: String
    let verify: (String) -> AppLockManager.PINResult
    @State private var pin = ""
    @State private var result: AppLockManager.PINResult?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 12) {
            SecureField(title, text: $pin)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 240)
                .multilineTextAlignment(.center)
                .focused($focused)
                .disabled(isLockedOut)
                .onChange(of: pin) { _, value in
                    if value.count == 6 {
                        result = verify(value)
                        if result != .accepted { pin = "" }
                    }
                }
            switch result {
            case .failed:
                Text(L("Wrong PIN. Try again."))
                    .font(.footnote)
                    .foregroundStyle(Color.kenniCoral)
            case .lockedOut(let until):
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = max(0, Int(until.timeIntervalSince(context.date)))
                    Text(seconds > 0
                         ? L("Too many wrong PINs. Try again in %d s.", seconds)
                         : L("You can try again now."))
                        .font(.footnote)
                        .foregroundStyle(Color.kenniCoral)
                        .onChange(of: seconds == 0) { _, done in
                            if done { result = nil; focused = true }
                        }
                }
            default:
                EmptyView()
            }
        }
        .onAppear { focused = true }
    }

    private var isLockedOut: Bool {
        if case .lockedOut(let until) = result { return until > Date() }
        return false
    }
}

/// Shows `AppLockManager.pinPrompt` in its own window above everything —
/// including sheets — so PIN-only devices confirm signatures like Face ID ones.
struct PINPromptHost: ViewModifier {
    @Environment(AppLockManager.self) private var lock
    @State private var window: UIWindow?

    func body(content: Content) -> some View {
        content.onChange(of: lock.pinPrompt?.id) { _, id in
            if id != nil { present() } else { dismiss() }
        }
    }

    private func present() {
        guard window == nil, let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }
        let host = UIHostingController(rootView: PINPromptView().environment(lock))
        host.view.backgroundColor = .clear
        let overlay = UIWindow(windowScene: scene)
        overlay.windowLevel = .alert + 1
        overlay.rootViewController = host
        overlay.overrideUserInterfaceStyle = .dark
        overlay.makeKeyAndVisible()
        window = overlay
    }

    private func dismiss() {
        window?.isHidden = true
        window = nil
    }
}

private struct PINPromptView: View {
    @Environment(AppLockManager.self) private var lock

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.largeTitle)
                    .foregroundStyle(KenniGradient.primary)
                    .accessibilityHidden(true)
                Text(lock.pinPrompt?.reason ?? "")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                PINEntry(title: L("Enter your KENNI PIN")) { pin in
                    lock.finishPINPrompt(with: pin)
                }
                Button(L("Cancel")) { _ = lock.finishPINPrompt(with: nil) }
                    .buttonStyle(KenniSecondaryButtonStyle())
            }
            .padding(24)
            .background(Color.kenniCard, in: RoundedRectangle(cornerRadius: 24))
            .padding(24)
        }
    }
}

extension View {
    func pinPromptHost() -> some View { modifier(PINPromptHost()) }
}
