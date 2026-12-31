import SwiftUI
import SwiftData

/// Your own seal with the code others scan. Meeting and scanning each other
/// completes both seals.
struct MySealView: View {
    @Binding var tab: MainTab
    @Environment(IdentityStore.self) private var identityStore
    @Query private var profiles: [UserProfile]
    @State private var session: MeetSession?
    @State private var card = ""
    @State private var showScanner = false

    private var name: String { profiles.first?.name ?? "" }

    var body: some View {
        FillingScroll {
            VStack(alignment: .leading, spacing: 18) {
                Text(name.isEmpty ? L("My seal") : L("%@'s seal", name)).kenniHeading(44)
                if let key = identityStore.identity?.publicKey, !card.isEmpty {
                    QRCodeView(content: card, sealKey: key)
                        .frame(maxWidth: 330)
                        .frame(maxWidth: .infinity)
                }
                Text(L("Meet up and scan each other. That completes both seals for good.")).kenniBody(20)
                Spacer(minLength: 0)
                Button(L("Scan their seal")) { showScanner = true }
                    .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
                if let link {
                    ShareLink(item: link) { Text(L("Can't meet? Send a link")) }
                        .buttonStyle(.kenni(.outlined(.white)))
                }
            }
        }
        .foregroundStyle(.white)
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                PersonColor.own.base
                if let key = identityStore.identity?.publicKey {
                    SealView(key: key, size: 500, color: Color(hex: 0x6F75CC), line: 0.45)
                        .offset(x: 0, y: -150)
                }
            }
            .ignoresSafeArea()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { MainTabBar(tab: $tab) }
        .statusBarStyle(.lightContent)
        .onAppear(perform: startSession)
        .onChange(of: name) { startSession() }
        .fullScreenCover(isPresented: $showScanner, onDismiss: startSession) {
            MeetView(session: session)
        }
    }

    private var link: URL? {
        guard let identity = identityStore.identity else { return nil }
        return try? IdentityBundle.make(identity: identity, name: name).shareURL
    }

    /// Every meeting gets a fresh nonce, so old photos of this code prove nothing.
    private func startSession() {
        guard let identity = identityStore.identity,
              let new = try? MeetSession(identity: identity, name: name) else { return }
        session = new
        card = (try? new.card()) ?? ""
    }
}
