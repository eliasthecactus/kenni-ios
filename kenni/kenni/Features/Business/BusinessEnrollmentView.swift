import SwiftUI
import UIKit

/// Turns this phone into a company device, with a one-time link or QR code from
/// a KENNI administrator.
struct BusinessEnrollmentView: View {
    let onClose: () -> Void
    @Environment(BusinessCredentialStore.self) private var businessStore
    @State private var pendingToken: String?
    @State private var isEnrolling = false
    @State private var errorMessage: String?

    init(token: String? = nil, onClose: @escaping () -> Void) {
        _pendingToken = State(initialValue: token)
        self.onClose = onClose
    }

    var body: some View {
        FillingScroll {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    CircleButton(icon: "xmark", label: L("Cancel"), action: onClose)
                        .disabled(isEnrolling)
                    Spacer()
                }
                Text(L("Set up a company phone")).kenniHeading(40)
                Text(L("Scan the one-time code from your KENNI administrator. This phone then gets its own key, which can be switched off at any time."))
                    .kenniNote(18)
                if isEnrolling {
                    ProgressView().tint(.kenniInk).frame(maxWidth: .infinity).padding(.vertical, 80)
                } else {
                    ScannerView { scanned($0) }
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(.kenni(17, .semibold))
                        .foregroundStyle(Color.kenniDanger)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(L("The link works once and expires after seven days.")).kenniNote()
                Spacer(minLength: 0)
            }
        }
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
        .task {
            guard let token = pendingToken else { return }
            pendingToken = nil
            if let link = BusinessEnrollmentLink(text: "kenni://business/enroll?token=\(token)") {
                await enroll(link)
            }
        }
    }

    private func scanned(_ value: String) {
        guard !isEnrolling else { return }
        guard let link = BusinessEnrollmentLink(text: value) else {
            errorMessage = L("That isn't a code for setting up a company phone.")
            return
        }
        Task { await enroll(link) }
    }

    private func enroll(_ link: BusinessEnrollmentLink) async {
        guard !isEnrolling else { return }
        isEnrolling = true
        errorMessage = nil
        defer { isEnrolling = false }
        do {
            try await businessStore.enroll(link: link)
            onClose()
        } catch APIError.http(409, _), APIError.http(410, _) {
            errorMessage = L("This link has expired or was already used.")
        } catch {
            errorMessage = L("That didn't work. Check your connection and try again.")
        }
    }
}

extension Notification.Name {
    static let kenniDeviceDidShake = Notification.Name("kenni.deviceDidShake")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        guard motion == .motionShake else { return }
        NotificationCenter.default.post(name: .kenniDeviceDidShake, object: nil)
    }
}
