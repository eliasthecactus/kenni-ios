import SwiftUI

/// The logo: a hexagon with a check mark, in one colour.
struct KenniMark: View {
    var size: CGFloat = 40
    var color: Color = .kenniInk
    var check: Color = .kenniGround

    var body: some View {
        ZStack {
            Hexagon()
                .fill(color)
            Hexagon()
                .stroke(color, style: StrokeStyle(lineWidth: 84 * scale, lineJoin: .round))
            CheckLine()
                .stroke(check, style: StrokeStyle(lineWidth: 86 * scale, lineCap: .round,
                                                  lineJoin: .round))
        }
        .frame(width: size, height: size * MarkSpace.height / MarkSpace.width)
        .accessibilityHidden(true)
    }

    private var scale: CGFloat { size / MarkSpace.width }

    private struct Hexagon: Shape {
        func path(in rect: CGRect) -> Path {
            MarkSpace.path([(512, 236), (744, 372), (744, 640), (512, 776), (280, 640), (280, 372)],
                           closed: true, in: rect)
        }
    }

    /// Runs past the edge of the hexagon, so the tip is cut off by it.
    private struct CheckLine: Shape {
        func path(in rect: CGRect) -> Path {
            MarkSpace.path([(398, 502), (500, 592), (830, 290)], closed: false, in: rect)
        }
    }
}

/// The coordinate space the mark was drawn in.
nonisolated private enum MarkSpace {
    static let width: CGFloat = 564
    static let height: CGFloat = 638

    static func path(_ points: [(CGFloat, CGFloat)], closed: Bool, in rect: CGRect) -> Path {
        var path = Path()
        path.addLines(points.map {
            CGPoint(x: ($0.0 - 230) * rect.width / width, y: ($0.1 - 188) * rect.height / height)
        })
        if closed { path.closeSubpath() }
        return path
    }
}
