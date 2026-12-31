import SwiftUI

extension Color {
    nonisolated init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

/// The colour a contact has on *this* phone. The phone picks it, so an impostor
/// can't choose a familiar one. Red is never in here: it only ever means danger.
nonisolated struct PersonColor: Equatable, Sendable {
    private let baseHex: UInt32
    private let lineHex: UInt32
    private let darkTintHex: UInt32

    private init(_ base: UInt32, _ line: UInt32, dark: UInt32) {
        baseHex = base
        lineHex = line
        darkTintHex = dark
    }

    /// Fills whole screens and tiles. White text on it is readable everywhere.
    var base: Color { Color(hex: baseHex) }
    /// The seal's lines on `base`.
    var line: Color { Color(hex: lineHex) }

    /// The seal's lines directly on the app's background.
    func tint(_ scheme: ColorScheme) -> Color {
        Color(hex: scheme == .dark ? darkTintHex : baseHex)
    }

    static let blue = PersonColor(0x1F5FA8, 0xB9D6F7, dark: 0x7DB2EE)
    static let violet = PersonColor(0x6A3FA0, 0xD9C4F2, dark: 0xBE9CE8)
    static let green = PersonColor(0x0F6F5C, 0xA9E0D2, dark: 0x5CC9B0)
    static let ochre = PersonColor(0x8F5A00, 0xF6D79B, dark: 0xE5AE4B)
    static let magenta = PersonColor(0xA12F6F, 0xF3BFDB, dark: 0xF08DC0)
    static let teal = PersonColor(0x0B6E86, 0xA9DDEA, dark: 0x6CC6DB)
    static let olive = PersonColor(0x56691A, 0xD9E6A4, dark: 0xB4C95E)
    static let slate = PersonColor(0x4A5B6C, 0xC9D5E0, dark: 0xA3B6C8)

    /// In the order they are handed out.
    static let all = [blue, violet, green, ochre, magenta, teal, olive, slate]

    /// Your own seal.
    static let own = PersonColor(0x3D43A0, 0xB4B8F2, dark: 0xA3A8F0)
    /// Danger, and nothing else.
    static let danger = PersonColor(0xC2201C, 0xFFC4BE, dark: 0xFF8A80)

    static func at(_ index: Int?) -> PersonColor {
        guard let index, index >= 0 else { return blue }
        return all[index % all.count]
    }
}
