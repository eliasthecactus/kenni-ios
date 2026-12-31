import Foundation
import Observation

/// Something from outside that wants the user's attention.
enum Incoming: Hashable, Identifiable {
    /// Someone asks whether it's really you.
    case request(String)
    /// A company says it's contacting you.
    case outbound(UUID)
    /// A family member's check failed, or they want help.
    case alert(UUID)
    /// kenni://x?b=<bundle>: the identity card rides inside the link.
    case link(String)
    case businessEnrollment(token: String)

    var id: Self { self }

    /// Questions expire after 90 seconds and a company setup can't be
    /// interrupted. The rest is still there a minute later.
    fileprivate var canWait: Bool {
        switch self {
        case .request, .businessEnrollment: false
        case .outbound, .alert, .link: true
        }
    }
}

/// App-wide triggers coming from outside SwiftUI (pushes, links). One shared
/// instance, because a notification can start the app before any view exists.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    /// Shown one after the other, first one first.
    private(set) var incoming: [Incoming] = []
    /// The answer to one of *our* requests arrived: the waiting screen fetches it now.
    var answeredRequestID: String?
    var businessRevoked = false

    func open(_ item: Incoming) {
        guard !incoming.contains(item) else { return }
        if case .request = item, let position = incoming.firstIndex(where: \.canWait) {
            incoming.insert(item, at: position)
        } else {
            incoming.append(item)
        }
    }

    func close(_ item: Incoming) {
        incoming.removeAll { $0 == item }
    }
}
