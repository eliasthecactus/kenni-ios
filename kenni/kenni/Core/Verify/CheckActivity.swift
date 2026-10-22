import ActivityKit
import Foundation

/// Starts and finishes the live-check Live Activity. Everything degrades
/// silently when Live Activities are turned off.
@MainActor
final class CheckActivity {
    private var activity: Activity<CheckActivityAttributes>?

    /// Starts the countdown and waits briefly for its push token, so the relay
    /// can flip it to "answered" while KENNI is in the background.
    func start(contactName: String, deadline: Date) async -> String? {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
        let attributes = CheckActivityAttributes(contactName: contactName, deadline: deadline)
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
        guard let activity else { return }
        let content = ActivityContent(state: CheckActivityAttributes.ContentState(phase: phase),
                                      staleDate: nil)
        await activity.end(content, dismissalPolicy: .after(.now.addingTimeInterval(60)))
        self.activity = nil
    }
}
