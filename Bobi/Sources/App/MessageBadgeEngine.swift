import Foundation

// MARK: - Unread messages: pure logic
//
// The chat apps (WeChat, DingTalk…) are read from the badge on their Dock icon, the number
// macOS shows when "Badge app icon" is on in their Notifications settings. No message content,
// no account, nothing over the network. MessageBadges (App) reads the Dock; this file only
// decides what the numbers mean. Checked by Bobi/Tests/MessageBadgeEngineTests.swift.

/// A chat app the island can watch.
struct MessageApp: Identifiable, Equatable, Sendable {
    /// Bundle identifier as it is usually published; matched by suffix, since some builds
    /// carry a team prefix ("5ZSL2CJU2T.com.dingtalk.mac").
    let id: String
    let name: String
    let color: String
    /// Watched unless the user turns it off.
    let onByDefault: Bool
    /// Other bundle identifiers the same app ships under.
    var aliases: [String] = []

    func matches(_ bundleId: String) -> Bool {
        ([id] + aliases).contains { bundleId == $0 || bundleId.hasSuffix("." + $0) }
    }
}

enum MessageBadgeEngine {

    static let apps: [MessageApp] = [
        MessageApp(id: "com.tencent.xinWeChat", name: "WeChat", color: "#07C160", onByDefault: true),
        MessageApp(id: "com.dingtalk.mac", name: "DingTalk", color: "#3296FA", onByDefault: true,
                   aliases: ["com.alibaba.DingTalkMac"]),
        MessageApp(id: "com.tencent.WeWorkMac", name: "WeCom", color: "#2B7BFF", onByDefault: false),
        MessageApp(id: "com.bytedance.lark.Feishu", name: "Feishu", color: "#3370FF", onByDefault: false,
                   aliases: ["com.electron.lark", "com.bytedance.lark"]),
        MessageApp(id: "com.tencent.qq", name: "QQ", color: "#12B7F5", onByDefault: false),
        MessageApp(id: "ru.keepcoder.Telegram", name: "Telegram", color: "#2AABEE", onByDefault: false,
                   aliases: ["org.telegram.desktop"]),
        MessageApp(id: "net.whatsapp.WhatsApp", name: "WhatsApp", color: "#25D366", onByDefault: false),
    ]

    static func app(for bundleId: String) -> MessageApp? {
        apps.first { $0.matches(bundleId) }
    }

    /// The Dock badge as a count: "3" → 3, "99+" → 99, "1,234" → 1234, "•" or "!" → 1 (an app
    /// that only says "something new"), empty or nil → nil (nothing).
    static func count(fromBadge badge: String?) -> Int? {
        guard let raw = badge?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let digits = raw.filter(\.isNumber)
        if let n = Int(String(digits)), n > 0 { return n }
        if !digits.isEmpty { return nil }     // "0"
        return 1
    }

    /// Total over the watched apps, and the app with the most (it colours the compact ear).
    static func summary(_ counts: [String: Int]) -> (total: Int, top: String?) {
        let positive = counts.filter { $0.value > 0 }
        let top = positive.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        return (positive.values.reduce(0, +), top)
    }

    /// "3", "99+".
    static func label(_ n: Int) -> String { n > 99 ? "99+" : "\(n)" }

    /// Apps whose count went up since the last read (a new message, not one read elsewhere).
    static func increased(from old: [String: Int], to new: [String: Int]) -> [String] {
        new.filter { $0.value > (old[$0.key] ?? 0) }.map(\.key).sorted()
    }
}
