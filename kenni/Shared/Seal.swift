import CryptoKit
import SwiftUI

/// The fine-line pattern drawn from someone's key, like the ones on banknotes.
/// The same key always gives the same seal, on every phone.
///
/// It helps people recognise each other. It is never the security check: that is
/// always the signature.
nonisolated struct SealPattern: Equatable, Sendable {
    /// One band of the pattern: the same wave drawn several times, each copy
    /// shifted a little.
    private struct Ring: Equatable, Sendable {
        var base: Double
        var amplitude: Double
        var frequency: Int
        var copies: Int
        var turn: Double
        var lobes = 0
        var lobeAmplitude = 0.0
    }

    /// `small` draws fewer lines, for sizes where they would blur together.
    enum Detail: Hashable, Sendable { case full, small }

    private let outer: Ring
    private let middle: Ring
    private let inner: Ring

    init(key: Data) {
        let digest = Array(SHA256.hash(data: Data("kenni/v1/seal".utf8) + key))
        var position = 0
        /// The next two bytes of the hash, as a number in the range.
        func pick(_ range: ClosedRange<Int>) -> Int {
            defer { position += 2 }
            let value = Int(digest[position]) << 8 | Int(digest[position + 1])
            return range.lowerBound + value % range.count
        }
        let fullTurn = 2 * Double.pi
        let lobes = pick(3...9)
        let lobeAmplitude = [0, 0.045, 0.075][pick(0...2)]
        outer = Ring(base: 0.94 - lobeAmplitude - 0.045, amplitude: 0.05,
                     frequency: lobes * pick(3...5), copies: 5, turn: fullTurn,
                     lobes: lobes, lobeAmplitude: lobeAmplitude)
        let petals = pick(3...9)
        let width = pick(0...2)
        middle = Ring(base: 0.52, amplitude: 0.16 + Double(width) * 0.045, frequency: petals,
                      copies: 13 + width * 2, turn: fullTurn * (0.4 + Double(pick(0...3)) * 0.14))
        inner = Ring(base: 0.17 + Double(pick(0...2)) * 0.03, amplitude: 0.1,
                     frequency: pick(2...6), copies: 8, turn: fullTurn * (pick(0...1) == 1 ? 1 : 0.5))
    }

    /// The pattern's own coordinate space is a 200 × 200 square.
    static let side: CGFloat = 200

    func rim(_ detail: Detail = .full) -> Path {
        var path = Path()
        Self.draw(outer, into: &path, detail: detail)
        return path
    }

    func whole(_ detail: Detail = .full) -> Path {
        var path = rim(detail)
        Self.draw(middle, into: &path, detail: detail)
        Self.draw(inner, into: &path, detail: detail)
        return path
    }

    private static func draw(_ ring: Ring, into path: inout Path, detail: Detail) {
        let copies = detail == .full ? ring.copies : (ring.copies + 1) / 2 + 1
        let steps = detail == .full
            ? min(720, max(180, ring.frequency * 26, ring.lobes * 30))
            : max(72, ring.frequency * 10)
        for copy in 0..<copies {
            let shift = Double(copy) / Double(copies) * ring.turn
            for step in 0..<steps {
                let t = Double(step) / Double(steps) * 2 * .pi
                let radius = 97 * (ring.base
                    + ring.amplitude * cos(Double(ring.frequency) * t + shift)
                    + ring.lobeAmplitude * cos(Double(ring.lobes) * t))
                let angle = t - .pi / 2
                let point = CGPoint(x: 100 + radius * cos(angle), y: 100 + radius * sin(angle))
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
        }
    }
}

/// Computed paths, kept so scrolling and animating never recalculates them.
nonisolated private final class SealCache: @unchecked Sendable {
    struct Paths { let rim: Path; let whole: Path }
    private struct Key: Hashable { let key: Data; let detail: SealPattern.Detail }

    static let shared = SealCache()
    private let lock = NSLock()
    private var stored: [Key: Paths] = [:]

    func paths(for key: Data, detail: SealPattern.Detail) -> Paths {
        lock.withLock {
            let id = Key(key: key, detail: detail)
            if let paths = stored[id] { return paths }
            let pattern = SealPattern(key: key)
            let paths = Paths(rim: pattern.rim(detail), whole: pattern.whole(detail))
            if stored.count > 200 { stored.removeAll() }
            stored[id] = paths
            return paths
        }
    }
}

/// Someone's seal. `line` is the stroke width in the pattern's own 200-point
/// space, so a seal keeps its look at every size.
struct SealView: View {
    enum Condition: Equatable {
        case whole
        /// Only the rim: you haven't met in person yet.
        case unfinished
        /// Torn in two: the check failed.
        case broken
    }

    let key: Data
    let size: CGFloat
    let color: Color
    var line: CGFloat = 0.7
    var condition: Condition = .whole

    private var detail: SealPattern.Detail { size < 72 ? .small : .full }
    private var strokeWidth: CGFloat { line * size / SealPattern.side }

    var body: some View {
        let paths = SealCache.shared.paths(for: key, detail: detail)
        Group {
            switch condition {
            case .whole:
                stroke(paths.whole)
            case .unfinished:
                ZStack {
                    stroke(paths.rim)
                    Circle()
                        .inset(by: size * 0.21)
                        .stroke(color, style: StrokeStyle(
                            lineWidth: strokeWidth * 2,
                            dash: [5 * size / SealPattern.side, 9 * size / SealPattern.side]))
                }
            case .broken:
                ZStack {
                    stroke(paths.whole)
                        .clipShape(TornHalf(isLeft: true))
                        .rotationEffect(.degrees(-7))
                        .offset(x: -0.06 * size, y: 0.03 * size)
                    stroke(paths.whole)
                        .clipShape(TornHalf(isLeft: false))
                        .rotationEffect(.degrees(6))
                        .offset(x: 0.06 * size, y: -0.03 * size)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func stroke(_ path: Path) -> some View {
        ScaledPath(path: path)
            .stroke(color, style: StrokeStyle(lineWidth: strokeWidth, lineJoin: .round))
    }
}

nonisolated private struct ScaledPath: Shape {
    let path: Path

    func path(in rect: CGRect) -> Path {
        path.applying(CGAffineTransform(scaleX: rect.width / SealPattern.side,
                                        y: rect.height / SealPattern.side))
    }
}

/// One side of a jagged tear down the middle.
nonisolated private struct TornHalf: Shape {
    let isLeft: Bool

    func path(in rect: CGRect) -> Path {
        let edge: CGFloat = isLeft ? -20 : 220
        var path = Path()
        path.move(to: CGPoint(x: edge, y: -20))
        for (x, y) in [(118, -20), (92, 48), (112, 84), (84, 122), (104, 158), (88, 220)] {
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: edge, y: 220))
        path.closeSubpath()
        return path.applying(CGAffineTransform(scaleX: rect.width / SealPattern.side,
                                               y: rect.height / SealPattern.side))
    }
}
