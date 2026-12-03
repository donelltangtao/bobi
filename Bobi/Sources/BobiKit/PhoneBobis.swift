import Foundation

// The Bobis on the iPhone (Botan's chat): the Mac publishes its Bobis, what they did lately and
// what waits for a tap (`MacBobis`, one record, encrypted); the iPhone sends a `BobiCommand`
// (run, turn on or off, open the PR / post the review, drop it). The Mac checks each command
// against its own Bobis and only runs these five actions, through brain, like its own buttons.

/// A Bobi as the iPhone sees it.
struct PhoneBobi: Codable, Equatable, Identifiable, Sendable {
    /// Something it made that waits for a tap: open the PR, post the review or the reply.
    struct Proposal: Codable, Equatable, Hashable, Sendable {
        /// The run it came from (brain's id for it)
        var t: String
        /// "pr", "review" or "issue-comment"
        var type: String
        var title: String
    }

    /// One of its last runs: what it worked on, and the start of what it wrote.
    struct Run: Codable, Equatable, Hashable, Sendable {
        var t: Date
        /// "ok", "error", "skipped"
        var status: String
        /// "schedule", "manual", "github", "mail", "watch"
        var trigger: String
        var title: String
        var text: String
    }

    var id: String
    var name: String
    var color: String
    var outfit: String
    var enabled: Bool
    var cloud: Bool
    var running: Bool
    /// What wakes it up, said the way the Mac says it ("Every day at 08:30", "On each new PR")
    var wake: String
    var next: Date?
    var waiting: [Proposal]
    /// Newest first, a few at most
    var runs: [Run]
}

/// What this Mac's Bobis are, for the iPhone.
struct MacBobis: Codable, Equatable, Sendable {
    var bobis: [PhoneBobi]
    var updatedAt: Date

    static let recordType = "MacBobis"
    static let recordName = "mac-bobis"

    func sameContent(as other: MacBobis) -> Bool { bobis == other.bobis }
}

/// What the iPhone may ask a Bobi to do.
enum BobiCommandAction: String, Codable, Sendable {
    case run, on, off, apply, discard
}

enum BobiCommand {
    static let recordType = "BobiCommand"
}
