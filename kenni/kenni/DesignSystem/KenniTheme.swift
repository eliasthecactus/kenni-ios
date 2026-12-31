import SwiftUI
import UIKit

// The look follows Swiss security printing: large type, solid colours, fine
// lines. Colour belongs to people (see `PersonColor`). Everything else is ink on
// paper, and red only ever means danger.

extension Color {
    /// Text, and the fill of the main button.
    static let kenniInk = adaptive(light: 0x17161A, dark: 0xFFFFFF)
    /// Text on top of `kenniInk`, and the page itself.
    static let kenniGround = adaptive(light: 0xFFFFFF, dark: 0x17161A)
    static let kenniSecondary = adaptive(light: 0x5B5963, dark: 0xB9B6C2)
    /// Quiet surfaces: option tiles, round buttons, input groups.
    static let kenniFill = adaptive(light: 0xF1F0F3, dark: 0x2B2932)
    static let kenniLine = adaptive(light: 0xE6E4EA, dark: 0x34323C)
    /// Danger as text or outline on the page.
    static let kenniDanger = adaptive(light: 0xC2201C, dark: 0xFF8A80)

    /// Fixed in both modes, for screens that are ink whatever the setting.
    static let kenniInkFixed = Color(hex: 0x17161A)

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }
}

extension Contact {
    var color: PersonColor { .at(colorIndex) }

    var isSealComplete: Bool { trustLevel == .verified }

    var sealCondition: SealView.Condition { isSealComplete ? .whole : .unfinished }
}

extension PersonColor {
    /// The least used colour on this phone. Never the one of somebody with the
    /// same name, so a second "Nora" always looks different from the first.
    @MainActor
    static func pick(for contact: Contact, among contacts: [Contact]) -> Int {
        let others = contacts.filter { $0.idKey != contact.idKey }
        let namesakes = Set(others.filter {
            Contact.sameName($0.name, contact.name) || Contact.sameName($0.displayName, contact.name)
                || Contact.sameName($0.displayName, contact.displayName)
        }.compactMap(\.colorIndex))
        var uses = Array(repeating: 0, count: all.count)
        for index in others.compactMap(\.colorIndex) where all.indices.contains(index) {
            uses[index] += 1
        }
        let allowed = all.indices.filter { !namesakes.contains($0) }
        return (allowed.isEmpty ? Array(all.indices) : allowed).min { uses[$0] < uses[$1] } ?? 0
    }
}

enum KenniTheme {
    /// Navigation bars and segmented controls are UIKit underneath and don't
    /// pick up SwiftUI fonts.
    static func applyToUIKit() {
        func font(_ weight: KenniWeight, _ size: CGFloat, _ style: UIFont.TextStyle) -> UIFont {
            guard let font = UIFont(name: weight.rawValue, size: size) else {
                return .preferredFont(forTextStyle: style)
            }
            return UIFontMetrics(forTextStyle: style).scaledFont(for: font)
        }
        let bar = UINavigationBar.appearance()
        bar.titleTextAttributes = [.font: font(.heavy, 18, .headline)]
        bar.largeTitleTextAttributes = [.font: font(.heavy, 36, .largeTitle)]
        UIBarButtonItem.appearance().setTitleTextAttributes(
            [.font: font(.semibold, 17, .body)], for: .normal)
    }
}
