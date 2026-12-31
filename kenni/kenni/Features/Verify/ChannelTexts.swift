import SwiftUI

/// Everything KENNI says about one kind of contact, in whole sentences: word
/// order differs too much between languages to put them together from parts.
extension ConversationChannel {
    var title: String {
        switch self {
        case .phone: L("Phone call")
        case .message: L("Message")
        case .video: L("Video call")
        }
    }

    var icon: String {
        switch self {
        case .phone: "phone"
        case .message: "message"
        case .video: "video"
        }
    }

    /// What you're wondering while you wait.
    var doubt: String {
        switch self {
        case .phone: L("Is this phone call real?")
        case .message: L("Is this message real?")
        case .video: L("Is this video call real?")
        }
    }

    /// The question on the other phone.
    func question(asker name: String) -> String {
        switch self {
        case .phone: L("Is that you on the phone with %@?", name)
        case .message: L("Is that you writing to %@?", name)
        case .video: L("Is that you on a video call with %@?", name)
        }
    }

    func explanation(asker name: String) -> String {
        switch self {
        case .phone: L("%@ is on a call with someone who says they're you.", name)
        case .message: L("%@ got a message from someone who says they're you.", name)
        case .video: L("%@ is on a video call with someone who looks like you.", name)
        }
    }

    /// `when` is already translated, like "4 seconds ago".
    func confirmation(from name: String, when: String) -> String {
        switch self {
        case .phone: L("%@'s phone confirmed your phone call %@.", name, when)
        case .message: L("%@'s phone confirmed the message %@.", name, when)
        case .video: L("%@'s phone confirmed your video call %@.", name, when)
        }
    }

    func denial(from name: String) -> String {
        switch self {
        case .phone: L("The real %@ just answered: “I'm not on the phone with you.”", name)
        case .message: L("The real %@ just answered: “I didn't write to you.”", name)
        case .video: L("The real %@ just answered: “I'm not on a video call with you.”", name)
        }
    }

    func alarmTitle(_ name: String) -> String {
        switch self {
        case .phone, .video: L("This isn't %@. Hang up.", name)
        case .message: L("This isn't %@. Stop replying.", name)
        }
    }

    /// What to do first when it isn't them.
    var firstStep: String {
        switch self {
        case .phone, .video: L("End the call. You don't owe an explanation.")
        case .message: L("Don't reply. You don't owe an explanation.")
        }
    }
}

/// "4 seconds ago" in the language chosen in the app.
enum RelativeTime {
    static func text(from date: Date, to now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = LanguageStore.shared.locale
        formatter.unitsStyle = .full
        // Never "in 0 seconds": an answer is always at least a second old.
        return formatter.localizedString(for: min(date, now.addingTimeInterval(-1)), relativeTo: now)
    }
}
