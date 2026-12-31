import SwiftUI

/// Four people, one seal.
struct WelcomeView: View {
    @Environment(OnboardingModel.self) private var model

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    artwork(width: geometry.size.width,
                            height: max(240, geometry.size.height * (geometry.size.height < 700 ? 0.42 : 0.5)))
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            KenniMark(size: 40)
                            Text(verbatim: "KENNI").font(.kenni(24, .heavy))
                            Spacer()
                            LanguagePickerButton()
                        }
                        .lineLimit(1)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        Text(L("Know who's really there")).kenniHeading(44)
                        Spacer(minLength: 20)
                        Button(L("Get my seal")) { model.path.append(.story) }
                            .buttonStyle(.kenniPrimary)
                        Button(L("I already have one")) { model.startRestore() }
                            .buttonStyle(.kenniText)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 24)
                    .padding(.bottom, 8)
                }
                .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .kenniScreen()
    }

    private func artwork(width: CGFloat, height: CGFloat) -> some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow { PersonColor.blue.base; PersonColor.violet.base }
            GridRow { PersonColor.green.base; PersonColor.ochre.base }
        }
        .overlay {
            // The key was picked for its shape.
            SealView(key: Data("tim".utf8), size: width * 1.18, color: .white, line: 0.5)
        }
        .frame(width: width, height: height)
        .clipped()
        .background(alignment: .top) {
            // Continues behind the clock.
            HStack(spacing: 0) { PersonColor.blue.base; PersonColor.violet.base }
                .frame(height: 400)
                .offset(y: -400)
        }
        .accessibilityHidden(true)
    }
}

/// Why, and how, in three pages.
struct StoryView: View {
    @Environment(OnboardingModel.self) private var model
    @State private var page = 0
    @Environment(\.dismiss) private var dismiss

    private struct Page {
        let color: PersonColor
        let condition: SealView.Condition
        let title: String
        let text: String
    }

    private var pages: [Page] {
        [
            Page(color: .danger, condition: .broken, title: L("Anyone can be faked"),
                 text: L("AI copies voices, chats and even video calls. “Hi, it's me, I'm in trouble” proves nothing any more.")),
            Page(color: .violet, condition: .whole, title: L("Your seal can't"),
                 text: L("It's drawn from a key that only your phone has. Meet the people you trust once and scan each other's seal.")),
            Page(color: .green, condition: .whole, title: L("One tap, and you know"),
                 text: L("Something feels off? Tap the person in KENNI. Their phone asks if it's really them, and only their key can answer.")),
        ]
    }

    var body: some View {
        let current = pages[page]
        FloodScreen(color: current.color.base) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    CircleButton(icon: "chevron.left", label: L("Back"), fill: .white,
                                 foreground: .kenniInkFixed) {
                        if page > 0 { page -= 1 } else { dismiss() }
                    }
                    Spacer()
                    Text(verbatim: "\(page + 1)/\(pages.count)")
                        .font(.kenni(18, .heavy))
                }
                FittingSeal(size: 310) {
                    SealView(key: Data("tim".utf8), size: $0, color: current.color.line, line: 0.65,
                             condition: current.condition)
                }
                .padding(.vertical, 8)
                Spacer(minLength: 0)
                Text(current.title).kenniHeading(46)
                Text(current.text).kenniBody(20)
                Button(L("Continue")) {
                    if page < pages.count - 1 { page += 1 } else { model.startNew() }
                }
                .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
                .padding(.top, 10)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: page)
        .toolbar(.hidden, for: .navigationBar)
    }
}
