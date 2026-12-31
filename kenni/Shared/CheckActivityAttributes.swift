import ActivityKit
import Foundation

/// The lock-screen / Dynamic Island countdown while a live check waits for an
/// answer. Shared by the app and the widget extension.
///
/// The relay can only push `answered` (it can't read the reply); the verdict
/// (`verified` / `answeredYes` / `denied` / `invalid`) is set by the app after
/// checking the signature against the stored key.
nonisolated struct CheckActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// waiting | answered | verified | answeredYes | denied | invalid | expired
        var phase: String
    }

    struct Wording: Codable, Hashable {
        let title: String
        let detail: String
    }

    let startedAt: Date
    let deadline: Date
    /// Public key, only used to draw the seal.
    let sealKey: Data
    let colorIndex: Int?
    let isSealComplete: Bool
    /// What to say in each phase. Written by the app, so it's in the language
    /// chosen there and not in the phone's.
    let wording: [String: Wording]
}
