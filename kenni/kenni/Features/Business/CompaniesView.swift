import SwiftUI
import UIKit

/// "Is it really your bank?" Two cases, two ways: you called them (their PIN),
/// or they called you (your KENNI ID).
struct CompaniesView: View {
    /// Nil when opened from simple mode, which has no tabs.
    let tab: Binding<MainTab>?
    @Environment(IdentityStore.self) private var identityStore
    @State private var pin = ""
    @State private var isChecking = false
    @State private var errorMessage: String?
    @State private var result: BusinessVerification?
    @State private var copied = false
    @FocusState private var pinFocused: Bool

    var body: some View {
        FillingScroll(padding: .init(top: 16, leading: 0, bottom: 0, trailing: 0)) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 18) {
                    if tab == nil { BackButton(isClose: true) }
                    Text(L("Is it really your bank?")).kenniHeading(44)
                    youCalled
                }
                .padding(.horizontal, 20)
                theyCalled
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let tab { MainTabBar(tab: tab) }
        }
        .fullScreenCover(item: $result) { CompanyResultView(verification: $0) }
    }

    private var youCalled: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("You called them: ask for their KENNI PIN"))
                .font(.kenni(21, .heavy))
                .fixedSize(horizontal: false, vertical: true)
            CodeField(code: $pin, label: L("6-digit PIN"), focused: $pinFocused)
                .onChange(of: pin) { errorMessage = nil }
            if let errorMessage {
                Text(errorMessage)
                    .font(.kenni(17, .semibold))
                    .foregroundStyle(Color.kenniDanger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button { check() } label: {
                if isChecking { ProgressView().tint(.kenniGround) } else { Text(L("Check this PIN")) }
            }
            .buttonStyle(.kenniPrimary)
            .disabled(pin.count != 6 || isChecking)
        }
    }

    private var theyCalled: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("They called you: read them your KENNI ID"))
                .font(.kenni(21, .heavy))
                .fixedSize(horizontal: false, vertical: true)
            if let id = identityStore.identity?.kenniID {
                Button {
                    UIPasteboard.general.string = id
                    copied = true
                } label: {
                    HStack(spacing: 12) {
                        Text(id)
                            .font(.kenniMono(27))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 17, weight: .bold))
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(id.map(String.init).joined(separator: " ")))
                .accessibilityHint(Text(L("Copies it")))
                .sensoryFeedback(.success, trigger: copied) { _, new in new }
            }
            Text(L("A real company can then send its name to this phone. If nothing arrives, hang up."))
                .kenniNote(18)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Reaches past the end, so the colour goes on behind the tab bar.
        .background(alignment: .top) { Color.kenniFill.padding(.bottom, -600) }
    }

    private func check() {
        guard pin.count == 6, !isChecking else { return }
        pinFocused = false
        isChecking = true
        Task {
            defer { isChecking = false }
            do {
                result = try await BusinessAPIClient.verifyBusiness(pin: pin)
                pin = ""
            } catch APIError.http(410, _) {
                errorMessage = L("This PIN isn't valid. It may be wrong, used or older than 90 seconds. Ask for a new one. If they can't give you one, hang up.")
            } catch APIError.http(429, _) {
                errorMessage = L("Too many tries. Wait a minute.")
            } catch {
                errorMessage = L("The PIN couldn't be checked. Are you online?")
            }
        }
    }
}

extension BusinessVerification: Identifiable {}

private struct CompanyResultView: View {
    let verification: BusinessVerification
    @Environment(\.dismiss) private var dismiss
    @State private var checkedAt = Date.now

    var body: some View {
        InkScreen {
            VStack(alignment: .leading, spacing: 18) {
                BusinessLogo(business: verification.business).padding(.top, 24)
                Text(L("This is really %@", verification.name)).kenniHeading(46)
                VStack(spacing: 0) {
                    if let representative = verification.representative {
                        InkFact(L("You're talking to"), representative.displayName)
                    }
                    InkFact(L("Address"), verification.address)
                    if let website = verification.websiteURL {
                        InkFact(L("Website"), website.host ?? website.absoluteString)
                    }
                    InkFact(L("Checked"), L("%@. This PIN can't be used again.",
                                            DateText.time(checkedAt)))
                }
                Text(L("This only counts if you called them, on a number you looked up yourself. Someone who called you could be passing on a PIN they just got from the real %@.",
                       verification.name))
                    .kenniBody(18)
                Text(L("A real bank never asks for your password or card PIN."))
                    .kenniBody(18)
                    .foregroundStyle(InkFact.quiet)
                Spacer(minLength: 12)
                Button(L("Done")) { dismiss() }
                    .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
            }
        }
        .sensoryFeedback(.success, trigger: verification.id, condition: { _, _ in true })
    }
}

/// Companies are always white on ink, so they never look like a person.
struct InkScreen<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View { FloodScreen(color: .kenniInkFixed, shrinksSeal: false) { content } }
}

struct InkFact: View {
    static let quiet = Color(hex: 0xDAD8E0)

    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.kenni(16)).foregroundStyle(Color(hex: 0xB9B6C2))
            Text(value)
                .font(.kenni(20, .semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 13)
        .overlay(alignment: .top) { Color(hex: 0x3A3842).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}

struct BusinessLogo: View {
    let business: BusinessProfile
    var size: CGFloat = 104

    var body: some View {
        AsyncImage(url: business.logoURL) { phase in
            if case .success(let image) = phase {
                image.resizable().scaledToFit().padding(size * 0.1)
            } else {
                Image(systemName: "building.2")
                    .font(.system(size: size * 0.42, weight: .medium))
                    .foregroundStyle(Color.kenniInkFixed)
            }
        }
        .frame(width: size, height: size)
        .background(.white, in: RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
        .accessibilityHidden(true)
    }
}
