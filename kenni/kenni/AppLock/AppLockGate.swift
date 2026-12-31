import SwiftUI
import UIKit

/// Keeps the content out of sight and out of reach while KENNI is locked. The
/// lock itself is in `AppLockWindow`, above any open sheet.
struct LockedContent<Content: View>: View {
    @Environment(AppLockManager.self) private var lock
    @ViewBuilder var content: Content

    var body: some View {
        content
            .accessibilityHidden(lock.isLocked)
            .overlay {
                if lock.isLocked { Color.kenniGround.ignoresSafeArea() }
            }
    }
}

/// Covers the whole app with the lock screen, or with the logo while the app
/// switcher is open, so neither people nor recovery words show up there.
/// Locks when KENNI goes to the background.
struct AppLockWindow: ViewModifier {
    let environment: AppEnvironment
    let isSetUp: Bool
    @Environment(AppLockManager.self) private var lock
    @Environment(\.scenePhase) private var scenePhase
    @State private var window = OverlayWindow(.lock)

    private var isNeeded: Bool {
        isSetUp && (lock.isLocked || (scenePhase != .active && !lock.isAskingSystem))
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: isNeeded, initial: true) { _, isNeeded in
                if isNeeded { window.show(CoverView().modifier(environment)) } else { window.hide() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { lock.lock() }
            }
    }

    private struct CoverView: View {
        @Environment(AppLockManager.self) private var lock

        var body: some View {
            if lock.isLocked {
                LockScreen()
            } else {
                KenniMark(size: 72)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.kenniGround.ignoresSafeArea())
            }
        }
    }
}

struct LockScreen: View {
    @Environment(AppLockManager.self) private var lock
    @State private var showRetry = false
    @State private var isPrompting = false

    var body: some View {
        FillingScroll {
            VStack(spacing: 24) {
                Spacer()
                KenniMark(size: 72)
                Text(verbatim: "KENNI").font(.kenni(34, .heavy))
                if lock.method == .pin {
                    PINEntry { lock.verifyPIN($0) }
                }
                Spacer()
                if lock.method != .pin, showRetry {
                    // Only after the automatic prompt was cancelled or failed.
                    Button(L("Unlock")) { Task { await unlock() } }
                        .buttonStyle(.kenniPrimary)
                }
            }
        }
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
        .task { await unlock() }
        // …and every time the app comes back while still locked.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await unlock() }
        }
    }

    private func unlock() async {
        guard lock.method != .pin, lock.isLocked, !isPrompting,
              UIApplication.shared.applicationState == .active else { return }
        isPrompting = true
        defer { isPrompting = false }
        if await !lock.unlockWithDeviceAuth(reason: L("Unlock KENNI")) { showRetry = true }
    }
}

/// Six-digit PIN field with wrong-PIN feedback and lockout countdown.
struct PINEntry: View {
    let verify: (String) -> AppLockManager.PINResult
    @State private var pin = ""
    @State private var result: AppLockManager.PINResult?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 12) {
            Text(L("Enter your KENNI PIN")).font(.kenni(19, .semibold))
            PINField(label: L("Enter your KENNI PIN"), pin: $pin)
                .focused($focused)
                .disabled(isLockedOut)
                .onChange(of: pin) { _, value in
                    guard value.count == 6 else { return }
                    result = verify(value)
                    if result != .accepted { pin = "" }
                }
            switch result {
            case .failed:
                errorText(L("Wrong PIN. Try again."))
            case .lockedOut(let until):
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = max(0, Int(until.timeIntervalSince(context.date)))
                    errorText(seconds > 0 ? L("Too many wrong PINs. Try again in %d s.", seconds)
                                          : L("You can try again now."))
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

    private func errorText(_ text: String) -> some View {
        Text(text)
            .font(.kenni(17, .semibold))
            .foregroundStyle(Color.kenniDanger)
            .multilineTextAlignment(.center)
    }

    private var isLockedOut: Bool {
        if case .lockedOut(let until) = result { return until > Date() }
        return false
    }
}

/// Hidden digits in a large outlined field.
struct PINField: View {
    let label: String
    @Binding var pin: String

    var body: some View {
        SecureField(label, text: $pin, prompt: Text(verbatim: "••••••"))
            .keyboardType(.numberPad)
            .font(.kenniMono(32))
            .multilineTextAlignment(.center)
            .frame(maxWidth: 300, minHeight: 66)
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.kenniInk, lineWidth: 2)
            }
            .accessibilityLabel(Text(label))
            .onChange(of: pin) { _, value in
                let digits = CodeFormat.digits(value)
                if digits != value { pin = digits }
            }
    }
}

/// Shows `AppLockManager.pinPrompt` above everything, so phones that only have a
/// PIN confirm signatures the same way as those with Face ID.
struct PINPromptWindow: ViewModifier {
    let environment: AppEnvironment
    @Environment(AppLockManager.self) private var lock
    @State private var window = OverlayWindow(.pin)

    func body(content: Content) -> some View {
        content.onChange(of: lock.pinPrompt?.id) { _, id in
            if id != nil { window.show(PINPromptView().modifier(environment)) } else { window.hide() }
        }
    }
}

private struct PINPromptView: View {
    @Environment(AppLockManager.self) private var lock

    var body: some View {
        FillingScroll {
            VStack(spacing: 24) {
                Spacer()
                KenniMark(size: 56)
                Text(lock.pinPrompt?.reason ?? "")
                    .font(.kenni(26, .heavy))
                    .multilineTextAlignment(.center)
                PINEntry { lock.finishPINPrompt(with: $0) }
                Spacer()
                Button(L("Cancel")) { _ = lock.finishPINPrompt(with: nil) }
                    .buttonStyle(.kenniSecondary)
            }
        }
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
    }
}
