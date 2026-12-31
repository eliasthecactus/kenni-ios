import SwiftUI

/// Atkinson Hyperlegible, a typeface made for people with low vision. All sizes
/// follow the text size set on the phone.
nonisolated enum KenniWeight: String {
    case regular = "AtkinsonHyperlegibleNext-Regular"
    case semibold = "AtkinsonHyperlegibleNext-SemiBold"
    case heavy = "AtkinsonHyperlegibleNext-ExtraBold"
}

extension Font {
    nonisolated static func kenni(_ size: CGFloat, _ weight: KenniWeight = .regular) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: textStyle(for: size))
    }

    /// For codes, PINs and fingerprints: every character has the same width, and
    /// 0/O and 1/l/I can't be mixed up.
    nonisolated static func kenniMono(_ size: CGFloat, bold: Bool = true) -> Font {
        .custom(bold ? "AtkinsonHyperlegibleMono-Bold" : "AtkinsonHyperlegibleMono-Medium",
                size: size, relativeTo: textStyle(for: size))
    }

    /// Large type grows more slowly than small type, like Apple's own styles.
    nonisolated private static func textStyle(for size: CGFloat) -> TextStyle {
        switch size {
        case 34...: .largeTitle
        case 26..<34: .title
        case 21..<26: .title2
        case 19..<21: .title3
        case 17..<19: .body
        case 15..<17: .subheadline
        default: .footnote
        }
    }
}
