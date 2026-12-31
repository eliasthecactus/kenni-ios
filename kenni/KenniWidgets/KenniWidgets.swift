import ActivityKit
import SwiftUI
import WidgetKit

@main
struct KenniWidgetsBundle: WidgetBundle {
    var body: some Widget {
        CheckLiveActivity()
    }
}

/// Lock screen + Dynamic Island while a live check waits for an answer, so
/// you can stay in your call and still see the result.
struct CheckLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CheckActivityAttributes.self) { context in
            let phase = Phase(context.state.phase, isStale: context.isStale)
            LockScreenView(attributes: context.attributes, phase: phase)
                .padding(18)
                .activityBackgroundTint(phase.color(of: context.attributes).base)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let attributes = context.attributes
            let phase = Phase(context.state.phase, isStale: context.isStale)
            let color = phase.color(of: attributes)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ActivitySeal(attributes: attributes, phase: phase, size: 56, color: color.tint(.dark))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if phase == .waiting {
                        Countdown(deadline: attributes.deadline)
                            .font(.kenni(24, .heavy))
                            .frame(width: 64, height: 56)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    WordingView(wording: phase.wording(of: attributes))
                }
            } compactLeading: {
                ActivitySeal(attributes: attributes, phase: phase, size: 26, color: color.tint(.dark))
            } compactTrailing: {
                if phase == .waiting {
                    Countdown(deadline: attributes.deadline)
                        .font(.kenni(16, .heavy))
                        .frame(width: 42)
                } else {
                    Image(systemName: phase.icon).foregroundStyle(color.tint(.dark))
                }
            } minimal: {
                if phase == .waiting {
                    ActivitySeal(attributes: attributes, phase: phase, size: 24, color: color.tint(.dark))
                } else {
                    Image(systemName: phase.icon).foregroundStyle(color.tint(.dark))
                }
            }
            .keylineTint(color.tint(.dark))
        }
    }
}

private enum Phase: String {
    case waiting, answered, verified, answeredYes, denied, invalid, expired

    init(_ raw: String, isStale: Bool) {
        let phase = Phase(rawValue: raw) ?? .waiting
        self = phase == .waiting && isStale ? .expired : phase
    }

    var isAlarm: Bool { self == .denied || self == .invalid }

    /// The person's colour, or red when it isn't them.
    func color(of attributes: CheckActivityAttributes) -> PersonColor {
        isAlarm ? .danger : .at(attributes.colorIndex)
    }

    func wording(of attributes: CheckActivityAttributes) -> CheckActivityAttributes.Wording {
        attributes.wording[rawValue] ?? .init(title: "KENNI", detail: "")
    }

    var icon: String {
        switch self {
        case .waiting, .answered: "ellipsis"
        case .verified, .answeredYes: "checkmark"
        case .denied, .invalid: "exclamationmark.triangle.fill"
        case .expired: "minus"
        }
    }
}

private struct ActivitySeal: View {
    let attributes: CheckActivityAttributes
    let phase: Phase
    let size: CGFloat
    let color: Color

    var body: some View {
        SealView(key: attributes.sealKey, size: size, color: color, line: size < 40 ? 2.2 : 1.3,
                 condition: phase.isAlarm ? .broken : attributes.isSealComplete ? .whole : .unfinished)
    }
}

private struct Countdown: View {
    let deadline: Date

    var body: some View {
        Text(timerInterval: Date.now...max(.now, deadline), countsDown: true)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

private struct WordingView: View {
    let wording: CheckActivityAttributes.Wording

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(wording.title).font(.kenni(20, .heavy))
            Text(wording.detail).font(.kenni(16))
        }
        .lineLimit(2)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LockScreenView: View {
    let attributes: CheckActivityAttributes
    let phase: Phase

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                ActivitySeal(attributes: attributes, phase: phase, size: 56,
                             color: phase.color(of: attributes).line)
                WordingView(wording: phase.wording(of: attributes))
                if phase == .waiting {
                    Countdown(deadline: attributes.deadline)
                        .font(.kenni(24, .heavy))
                        .frame(width: 64)
                } else {
                    Image(systemName: phase.icon).font(.system(size: 26, weight: .bold))
                }
            }
            if phase == .waiting {
                ProgressView(timerInterval: attributes.startedAt...max(attributes.startedAt, attributes.deadline),
                             countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.linear)
                    .tint(.white)
            }
        }
        .foregroundStyle(.white)
    }
}
