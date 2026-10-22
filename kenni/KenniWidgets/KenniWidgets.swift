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
            LockScreenView(attributes: context.attributes, phase: context.state.phase,
                           isStale: context.isStale)
                .padding(16)
                .activityBackgroundTint(Color(red: 0.05, green: 0.04, blue: 0.11))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let phase = Phase(context.state.phase, isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: phase.icon)
                        .font(.title2)
                        .foregroundStyle(phase.color)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if phase == .waiting {
                        Text(timerInterval: Date.now...context.attributes.deadline, countsDown: true)
                            .monospacedDigit()
                            .frame(width: 50)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.contactName).font(.headline)
                        Text(phase.title).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: phase.icon).foregroundStyle(phase.color)
            } compactTrailing: {
                if phase == .waiting {
                    Text(timerInterval: Date.now...context.attributes.deadline, countsDown: true)
                        .monospacedDigit()
                        .frame(width: 40)
                } else {
                    Text(phase.short).foregroundStyle(phase.color)
                }
            } minimal: {
                Image(systemName: phase.icon).foregroundStyle(phase.color)
            }
        }
    }
}

private enum Phase: Equatable {
    case waiting, answered, verified, denied, invalid, expired

    init(_ raw: String, isStale: Bool) {
        switch raw {
        case "answered": self = .answered
        case "verified": self = .verified
        case "denied": self = .denied
        case "invalid": self = .invalid
        case "expired": self = .expired
        default: self = isStale ? .expired : .waiting
        }
    }

    var icon: String {
        switch self {
        case .waiting: "person.fill.questionmark"
        case .answered: "envelope.badge.fill"
        case .verified: "checkmark.seal.fill"
        case .denied, .invalid: "exclamationmark.octagon.fill"
        case .expired: "clock.badge.xmark"
        }
    }

    var color: Color {
        switch self {
        case .verified: .cyan
        case .denied, .invalid: Color(red: 0.98, green: 0.36, blue: 0.27)
        case .answered: .blue
        default: .orange
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .waiting: "Waiting for their confirmation…"
        case .answered: "Answered — open KENNI for the result"
        case .verified: "Confirmed by their phone"
        case .denied: "Says it's NOT them — hang up"
        case .invalid: "Invalid answer — be careful"
        case .expired: "No answer"
        }
    }

    var short: LocalizedStringKey {
        switch self {
        case .verified: "OK"
        case .denied, .invalid: "STOP"
        case .answered: "…"
        default: "–"
        }
    }
}

private struct LockScreenView: View {
    let attributes: CheckActivityAttributes
    let phase: String
    let isStale: Bool

    var body: some View {
        let state = Phase(phase, isStale: isStale)
        HStack(spacing: 14) {
            Image(systemName: state.icon)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(state.color)
            VStack(alignment: .leading, spacing: 3) {
                Text("KENNI live check").font(.caption).foregroundStyle(.secondary)
                Text(attributes.contactName).font(.headline)
                Text(state.title).font(.subheadline)
            }
            Spacer()
            if state == .waiting {
                Text(timerInterval: Date.now...attributes.deadline, countsDown: true)
                    .font(.title3.monospacedDigit().bold())
                    .frame(width: 60)
            }
        }
        .foregroundStyle(.white)
    }
}
