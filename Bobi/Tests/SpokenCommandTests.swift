import Foundation

// Standalone checks for SpokenCommand. Not part of the app target.
//   swiftc -parse-as-library -o /tmp/spoken-command-tests \
//     Bobi/Sources/App/SpokenCommand.swift Bobi/Tests/SpokenCommandTests.swift && /tmp/spoken-command-tests

@main
struct SpokenCommandTests {
    static func main() {
        var failed = 0
        func check(_ text: String, _ expected: String?) {
            let got: String?
            if case .addTodo(let body)? = SpokenCommand.parse(text) { got = body } else { got = nil }
            if got == expected { print("  ✓ \(text)") } else { failed += 1; print("  ✗ \(text) → \(got ?? "nil")") }
        }
        check("啵比，帮我加个待办，明天下午三点给王总打电话。", "明天下午三点给王总打电话")
        check("波比，提醒我周五交报告。", "周五交报告")
        check("包比记一下买牛奶", "买牛奶")
        check("包庇，添加一个待办：明天交房租", "明天交房租")
        check("Bobby, remind me to call mum at 7pm.", "call mum at 7pm")
        check("Bobi add a todo buy milk", "buy milk")
        check("啵比，请帮我加一个待办，半小时后喝水", "半小时后喝水")
        check("啵比，待办事项：买菜", "买菜")
        check("啵比，别忘了明天带伞", "明天带伞")
        check("波比，帮我加个代办，明天下午三点给王总打电话。", "明天下午三点给王总打电话")
        check("沃比，半小时后提醒我喝水。", "半小时后喝水")
        check("啵比，明天早上记得带伞", "明天早上带伞")
        check("握笔，记一下，买牛奶。", "买牛奶")
        check("播笔，提醒我周五交报告", "周五交报告")
        check("伯笔，加个待办，开会", "开会")
        // Dictation, not a command
        check("握笔写字要端正", nil)
        check("铅笔，记一下", nil)
        check("提醒我一下明天开会", nil)
        check("今天天气很好", nil)
        check("波比是谁？", nil)
        check("啵比，加个待办", nil)
        check("宝贝提醒我买牛奶", nil)
        print(failed == 0 ? "All spoken command checks passed." : "\(failed) check(s) failed.")
        exit(failed == 0 ? 0 : 1)
    }
}
