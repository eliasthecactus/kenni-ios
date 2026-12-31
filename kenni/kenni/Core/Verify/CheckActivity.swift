import ActivityKit
import Foundation

/// Starts and finishes the live-check Live Activity. Everything degrades
/// silently when Live Activities are turned off.
@MainActor
final class CheckActivity {
    private var activity: Activity<CheckActivityAttributes>?

    /// Starts the countdown and waits briefly for its push token, so the relay
    /// can flip it to "answered" while KENNI is in the background.
    func start(for contact: Contact, channel: ConversationChannel, deadline: Date) async -> String? {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
        let attributes = CheckActivityAttributes(
            startedAt: .now, deadline: deadline, sealKey: contact.idKey,
            colorIndex: contact.colorIndex, isSealComplete: contact.isSealComplete,
            wording: Self.wording(name: contact.displayName, channel: channel))
        let content = ActivityContent(state: CheckActivityAttributes.ContentState(phase: "waiting"),
                                      staleDate: deadline)
        guard let activity = try? Activity.request(attributes: attributes, content: content,
                                                   pushType: .token) else { return nil }
        self.activity = activity
        return await withTaskGroup(of: String?.self) { group in
            group.addTask {
                for await token in activity.pushTokenUpdates {
                    return token.map { String(format: "%02x", $0) }.joined()
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(2))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Shows the verdict, then removes the activity after a short while.
    func finish(phase: String) async {
        await end(phase: phase, dismissal: .after(.now.addingTimeInterval(60)))
    }

    /// The question never went out, or you stopped waiting: nothing to show.
    func cancel() async {
        await end(phase: "expired", dismissal: .immediate)
    }

    private func end(phase: String, dismissal: ActivityUIDismissalPolicy) async {
        guard let activity else { return }
        self.activity = nil
        let content = ActivityContent(state: CheckActivityAttributes.ContentState(phase: phase),
                                      staleDate: nil)
        await activity.end(content, dismissalPolicy: dismissal)
    }

    private static func wording(name: String, channel: ConversationChannel)
        -> [String: CheckActivityAttributes.Wording] {
        let alarm = channel.alarmTitle(name)
        return [
            "waiting": .init(title: L("Asking %@", name), detail: channel.doubt),
            "answered": .init(title: L("%@ answered", name), detail: L("Open KENNI for the result")),
            "verified": .init(title: L("It's really %@", name), detail: L("Confirmed and signed")),
            "answeredYes": .init(title: L("%@'s phone said yes", name), detail: L("Open KENNI for the details")),
            "denied": .init(title: alarm, detail: L("The real %@ just said so", name)),
            "invalid": .init(title: alarm, detail: L("The answer wasn't theirs")),
            "expired": .init(title: L("%@ didn't answer", name), detail: L("That proves nothing either way")),
        ]
    }
}
