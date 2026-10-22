import ActivityKit
import Foundation

/// The lock-screen / Dynamic Island countdown while a live check waits for an
/// answer. Shared by the app and the widget extension.
///
/// The relay can only push `answered` (it can't read the reply); the verdict
/// (`verified` / `denied` / `invalid`) is set by the app after checking the
/// signature against the stored key.
nonisolated struct CheckActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// waiting | answered | verified | denied | invalid | expired
        var phase: String
    }

    let contactName: String
    let deadline: Date
}
