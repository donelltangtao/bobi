import Foundation

// Standalone checks for MessageBadgeEngine. Not part of the app target.
//   swiftc -parse-as-library -o /tmp/message-badge-tests \
//     Bobi/Sources/App/MessageBadgeEngine.swift Bobi/Tests/MessageBadgeEngineTests.swift \
//     && /tmp/message-badge-tests

@main
struct MessageBadgeEngineTests {
    static func main() {
        var failed = 0
        func check(_ label: String, _ ok: Bool, _ detail: String = "") {
            if ok { print("  ✓ \(label)") } else { failed += 1; print("  ✗ \(label) \(detail)") }
        }
        check("plain number", MessageBadgeEngine.count(fromBadge: "3") == 3)
        check("99+", MessageBadgeEngine.count(fromBadge: "99+") == 99)
        check("thousands separator", MessageBadgeEngine.count(fromBadge: "1,234") == 1234)
        check("dot means one", MessageBadgeEngine.count(fromBadge: "•") == 1)
        check("zero is nothing", MessageBadgeEngine.count(fromBadge: "0") == nil)
        check("empty is nothing", MessageBadgeEngine.count(fromBadge: "  ") == nil && MessageBadgeEngine.count(fromBadge: nil) == nil)

        check("wechat by id", MessageBadgeEngine.app(for: "com.tencent.xinWeChat")?.name == "WeChat")
        check("dingtalk with team prefix", MessageBadgeEngine.app(for: "5ZSL2CJU2T.com.dingtalk.mac")?.name == "DingTalk")
        check("dingtalk old id", MessageBadgeEngine.app(for: "com.alibaba.DingTalkMac")?.name == "DingTalk")
        check("lookalike not matched", MessageBadgeEngine.app(for: "com.tencent.xinWeChatHelper") == nil)
        check("unknown app", MessageBadgeEngine.app(for: "com.apple.Safari") == nil)

        let s = MessageBadgeEngine.summary(["a": 3, "b": 12, "c": 0])
        check("summary total", s.total == 15)
        check("summary top", s.top == "b")
        check("summary empty", MessageBadgeEngine.summary([:]).total == 0 && MessageBadgeEngine.summary([:]).top == nil)
        check("label caps at 99+", MessageBadgeEngine.label(120) == "99+" && MessageBadgeEngine.label(7) == "7")
        check("increased", MessageBadgeEngine.increased(from: ["a": 3, "b": 5], to: ["a": 4, "b": 2, "c": 1]) == ["a", "c"])
        check("read elsewhere is not new", MessageBadgeEngine.increased(from: ["a": 3], to: ["a": 0]).isEmpty)

        print(failed == 0 ? "All message badge checks passed." : "\(failed) check(s) failed.")
        exit(failed == 0 ? 0 : 1)
    }
}
