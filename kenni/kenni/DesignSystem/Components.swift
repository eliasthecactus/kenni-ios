import SwiftUI
import UIKit

// MARK: - Buttons

/// 60-point buttons with one of three looks. Colours are passed in, because the
/// same button sits on paper, on a person's colour and on red.
struct KenniButtonStyle: ButtonStyle {
    enum Look {
        case filled(Color, text: Color)
        case outlined(Color)
        case plain(Color)
    }

    let look: Look
    var height: CGFloat = 60
    var fontSize: CGFloat = 19
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.kenni(fontSize, .heavy))
            .multilineTextAlignment(.center)
            .foregroundStyle(foreground)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: height)
            .background { background }
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch look {
        case .filled(_, let text): text
        case .outlined(let color), .plain(let color): color
        }
    }

    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        switch look {
        case .filled(let color, _): shape.fill(color)
        case .outlined(let color): shape.strokeBorder(color, lineWidth: 2)
        case .plain: Color.clear
        }
    }
}

extension ButtonStyle where Self == KenniButtonStyle {
    /// Ink on paper: the main action.
    static var kenniPrimary: KenniButtonStyle { .init(look: .filled(.kenniInk, text: .kenniGround)) }
    static var kenniSecondary: KenniButtonStyle { .init(look: .outlined(.kenniInk)) }
    static var kenniText: KenniButtonStyle { .init(look: .plain(.kenniInk), height: 48) }
    static var kenniDanger: KenniButtonStyle { .init(look: .outlined(.kenniDanger)) }

    static func kenni(_ look: KenniButtonStyle.Look, height: CGFloat = 60,
                      fontSize: CGFloat = 19) -> KenniButtonStyle {
        .init(look: look, height: height, fontSize: fontSize)
    }
}

/// The round 44-point buttons at the top of a screen.
struct CircleButton: View {
    let icon: String
    let label: String
    var fill: Color = .kenniFill
    var foreground: Color = .kenniInk
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CircleIcon(icon: icon, fill: fill, foreground: foreground)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}

struct CircleIcon: View {
    let icon: String
    var fill: Color = .kenniFill
    var foreground: Color = .kenniInk
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(foreground)
            .frame(width: size, height: size)
            .background(fill, in: Circle())
            .contentShape(Circle())
    }
}

struct BackButton: View {
    var fill: Color = .kenniFill
    var foreground: Color = .kenniInk
    var isClose = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        CircleButton(icon: isClose ? "xmark" : "chevron.left",
                     label: isClose ? L("Close") : L("Back"),
                     fill: fill, foreground: foreground) { dismiss() }
    }
}

// MARK: - Text

extension View {
    /// Big headings with tightly set lines.
    func kenniHeading(_ size: CGFloat = 44) -> some View {
        font(.kenni(size, .heavy).leading(.tight))
            .tightLines()
            .tracking(-0.02 * size)
            // Already large. Any bigger and long words break in the middle.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    /// Before iOS 26 the lines simply keep the font's own spacing.
    @ViewBuilder
    private func tightLines() -> some View {
        if #available(iOS 26, *) { lineHeight(.multiple(factor: 1.06)) } else { self }
    }

    func kenniBody(_ size: CGFloat = 18) -> some View {
        font(.kenni(size))
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Quieter explanations on the page.
    func kenniNote(_ size: CGFloat = 17) -> some View {
        kenniBody(size).foregroundStyle(Color.kenniSecondary)
    }
}

struct FingerprintText: View {
    let fingerprint: String
    var size: CGFloat = 17

    var body: some View {
        Text(fingerprint)
            .font(.kenniMono(size, bold: false))
            .textSelection(.enabled)
            .accessibilityLabel(Text(fingerprint.map(String.init).joined(separator: " ")))
    }
}

// MARK: - Layout

/// A screen whose buttons sit at the bottom, and which scrolls as soon as the
/// text is too large to fit.
struct FillingScroll<Content: View>: View {
    var padding = EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                content
                    .padding(padding)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

extension EnvironmentValues {
    /// How much a `FittingSeal` shrinks to make room for the text.
    @Entry var sealScale: CGFloat = 1
}

/// A page with a large seal. The words matter more: the seal gets smaller until
/// everything fits, and only then does the page scroll. Not for pages with text
/// fields, because the content exists once per size.
struct SealPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            ForEach([1, 0.85, 0.7, 0.55] as [CGFloat], id: \.self) { scale in
                page.environment(\.sealScale, scale).frame(maxHeight: .infinity)
            }
            ScrollView { page.environment(\.sealScale, 0.55) }
                .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var page: some View {
        content
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
    }
}

/// The seal of a `SealPage`, with whatever belongs on top of it.
struct FittingSeal<Content: View>: View {
    let size: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content
    @Environment(\.sealScale) private var scale

    var body: some View {
        content(size * scale)
            .frame(width: size * scale, height: size * scale)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}

/// A whole screen in one colour with white text: asking, confirmed, danger.
struct FloodScreen<Content: View>: View {
    let color: Color
    /// False for pages with text fields or a code to scan (see `SealPage`).
    var shrinksSeal = true
    @ViewBuilder var content: Content

    var body: some View {
        Group {
            if shrinksSeal { SealPage { content } } else { FillingScroll { content } }
        }
            .foregroundStyle(.white)
            .background(color.ignoresSafeArea())
            .statusBarStyle(.lightContent)
    }
}

/// One fact per row, separated by hairlines.
struct FactRow<Value: View>: View {
    let label: String
    @ViewBuilder var value: Value

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                labelText
                Spacer(minLength: 12)
                value.multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading, spacing: 4) {
                labelText
                value
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.kenni(18, .semibold))
        .padding(.vertical, 15)
        .overlay(alignment: .top) { Color.kenniLine.frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private var labelText: some View {
        Text(label).font(.kenni(18)).foregroundStyle(Color.kenniSecondary)
    }
}

extension FactRow where Value == Text {
    init(_ label: String, _ value: String) {
        self.init(label: label) { Text(value) }
    }
}

/// A numbered instruction.
struct StepRow: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.kenni(18, .heavy))
            Text(text)
                .font(.kenni(18))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// An explanation with a small symbol, on a quiet surface.
struct NoteBox: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .bold))
                .accessibilityHidden(true)
            Text(text)
                .font(.kenni(17))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(Color.kenniFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Two choices side by side.
struct SegmentedChoice<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String)]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            ForEach(options, id: \.value) { option in
                let isSelected = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.title)
                        .font(.kenni(17, .heavy))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(isSelected ? Color.kenniInk : .kenniSecondary)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(isSelected ? Color.kenniGround : .clear,
                                    in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color.kenniFill, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
        .animation(.snappy(duration: 0.2), value: selection)
    }
}

// MARK: - Codes

enum CodeFormat {
    /// "482913" → "482 913"
    static func grouped(_ code: String) -> String {
        guard code.count > 3 else { return code }
        return "\(code.prefix(3)) \(code.dropFirst(3))"
    }

    /// Up to six plain digits, whatever was typed or pasted.
    static func digits(_ text: String) -> String {
        String(text.compactMap { $0.wholeNumberValue.map(String.init) }.joined().prefix(6))
    }
}

/// A six-digit input that shows its digits in two groups of three. The groups are
/// only drawn: putting the gap into the text itself while someone is typing fast
/// swallows digits.
struct CodeField: View {
    @Binding var code: String
    let label: String
    var focused: FocusState<Bool>.Binding?
    @State private var text = ""

    var body: some View {
        field
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .font(.kenniMono(40))
            .multilineTextAlignment(.center)
            .foregroundStyle(.clear)
            .tint(.clear)
            .frame(maxWidth: .infinity, minHeight: 76)
            .overlay {
                Text(digits)
                    .font(.kenniMono(40))
                    .tracking(3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 12)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .background(Color.kenniGround, in: shape)
            .overlay { shape.strokeBorder(Color.kenniInk, lineWidth: 2) }
            .accessibilityLabel(Text(label))
            .onChange(of: text) { _, value in
                let digits = CodeFormat.digits(value)
                if digits != value { text = digits }
                if digits != code { code = digits }
            }
            .onChange(of: code) { _, value in
                if value != text { text = value }
            }
    }

    /// The digits so far, and faint zeros for the ones still missing.
    private var digits: AttributedString {
        let typed = CodeFormat.grouped(CodeFormat.digits(text))
        var entered = AttributedString(typed)
        entered.foregroundColor = Color.kenniInk
        var missing = AttributedString(String("000 000".dropFirst(typed.count)))
        missing.foregroundColor = Color.kenniSecondary.opacity(0.6)
        return entered + missing
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 20, style: .continuous) }

    @ViewBuilder
    private var field: some View {
        let input = TextField(label, text: $text, prompt: Text(verbatim: ""))
        if let focused { input.focused(focused) } else { input }
    }
}

/// Six digits to read out loud.
struct CodeDisplay: View {
    let code: String
    let color: Color

    var body: some View {
        Text(CodeFormat.grouped(code))
            .font(.kenniMono(60))
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 104)
            .background(color, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityLabel(Text(code.map(String.init).joined(separator: ", ")))
    }
}

// MARK: - System details

extension View {
    /// White or black clock and battery, for screens with their own background.
    func statusBarStyle(_ style: UIStatusBarStyle) -> some View {
        background(StatusBarStyleSetter(style: style).frame(width: 0, height: 0))
    }

    /// Hides the system navigation bar but keeps the swipe back gesture.
    func kenniScreen() -> some View {
        toolbar(.hidden, for: .navigationBar)
            .background(Color.kenniGround.ignoresSafeArea())
            .foregroundStyle(Color.kenniInk)
    }
}

/// Sheets and pages that keep a system navigation bar (settings and the like).
extension View {
    func kenniPage(_ title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .background(Color.kenniGround.ignoresSafeArea())
            .foregroundStyle(Color.kenniInk)
            .font(.kenni(17))
            .tint(.kenniInk)
    }
}

private struct StatusBarStyleSetter: UIViewControllerRepresentable {
    let style: UIStatusBarStyle

    func makeUIViewController(context: Context) -> Controller { Controller(style: style) }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.style = style }

    final class Controller: UIViewController {
        var style: UIStatusBarStyle
        init(style: UIStatusBarStyle) {
            self.style = style
            super.init(nibName: nil, bundle: nil)
        }
        @available(*, unavailable) required init?(coder: NSCoder) { nil }
        override var preferredStatusBarStyle: UIStatusBarStyle { style }
    }
}

extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    open override func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer != interactivePopGestureRecognizer || viewControllers.count > 1
    }
}
