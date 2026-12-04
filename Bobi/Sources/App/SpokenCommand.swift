import Foundation

// MARK: - "啵比，帮我加个待办，明天下午三点给王总打电话"
//
// A dictation that starts by calling Bobi and asks for a to-do is not pasted: it becomes a
// to-do in Reminders (CalendarController.addTodo). Everything else is dictation as before.
// Pure; checked by Bobi/Tests/SpokenCommandTests.swift.

enum SpokenCommand: Equatable, Sendable {
    /// What the to-do says, with its time words still in it ("明天下午三点给王总打电话").
    case addTodo(String)

    /// How the recognizers write Bobi's name.
    static let names = ["啵比", "波比", "包比", "宝比", "寶比", "包庇", "播比", "剥比", "沃比", "博比", "伯比", "卜比", "啵啵",
                        "bobi", "bobby", "bobbie", "bobie", "boby"]

    /// The words that ask for a to-do, longest first so "加个待办" wins over "加个".
    static let intents: [String] = {
        let base = [
            "添加一个待办", "添加一条待办", "新增一个待办", "新建一个待办", "加一个待办", "加一条待办", "记一个待办",
            "添加待办", "新增待办", "新建待办", "创建待办", "加个待办", "记个待办", "建个待办", "加待办",
            "添加一個待辦", "新增一個待辦", "加一個待辦", "添加待辦", "新增待辦", "加個待辦", "記個待辦", "加待辦",
            "提醒一下我", "帮我提醒", "幫我提醒", "提醒我", "别忘了", "別忘了", "不要忘了", "记一下", "記一下",
            "记得", "記得", "记下", "記下", "待办", "待辦",
            "add a to-do", "add a todo", "add to-do", "add todo", "remind me to", "remind me", "to-do", "todo",
        ]
        // Recognizers often write 待办 as its homophone 代办.
        let homophones = base.filter { $0.contains("待办") || $0.contains("待辦") }
            .map { $0.replacingOccurrences(of: "待办", with: "代办").replacingOccurrences(of: "待辦", with: "代辦") }
        return (base + homophones).sorted { $0.count > $1.count }
    }()

    private static let fillers = ["请", "請", "帮我", "幫我", "给我", "給我", "麻烦", "麻煩", "你", "please", "can you", "could you"]
    private static let separators = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols)

    /// The command in `text`, or nil when it is dictation.
    static func parse(_ text: String) -> SpokenCommand? {
        var rest = Substring(text.trimmingCharacters(in: separators))
        if let name = names.first(where: { rest.lowercased().hasPrefix($0) }) {
            rest = rest.dropFirst(name.count)
        } else if soundsLikeBobi(String(rest.prefix(2))) {
            // The recognizer wrote the name with other characters (握笔, 播笔…): it sounds the same.
            rest = rest.dropFirst(2)
        } else {
            return nil
        }
        rest = trimmed(rest)
        var dropped = true
        while dropped {
            dropped = false
            for filler in fillers where rest.lowercased().hasPrefix(filler) {
                rest = trimmed(rest.dropFirst(filler.count))
                dropped = true
            }
        }
        // The ask comes first ("提醒我周五交报告") or after the time ("半小时后提醒我喝水"):
        // the earliest one counts, and what is said around it is the to-do.
        let lower = String(rest.lowercased())
        var found: (word: String, start: Int)?
        for word in intents {   // longest first: on a tie the longer one is kept
            guard let range = lower.range(of: word) else { continue }
            let start = lower.distance(from: lower.startIndex, to: range.lowerBound)
            if found == nil || start < found!.start { found = (word, start) }
        }
        guard let (intent, start) = found else { return nil }
        // Only near the start: "啵比，今天的会议很重要，记得…" is not a to-do.
        guard start <= 12 else { return nil }
        let before = rest.prefix(start).trimmingCharacters(in: separators)
        rest = trimmed(rest.dropFirst(start + intent.count))
        if !before.isEmpty { rest = Substring(before) + rest }
        // "提醒我一下", "记一下：", "待办事项"
        for tail in ["一下", "事项", "事項", "一个", "一個", "个", "個", "to"] where rest.lowercased().hasPrefix(tail) {
            rest = trimmed(rest.dropFirst(tail.count))
        }
        let body = rest.trimmingCharacters(in: separators)
        guard !body.isEmpty else { return nil }
        return .addTodo(body)
    }

    /// Two Chinese characters read "bo bi", "wo bi", "bao bi", "po bi"… (tones ignored).
    static func soundsLikeBobi(_ two: String) -> Bool {
        guard two.count == 2, two.unicodeScalars.allSatisfy({ (0x4E00...0x9FFF).contains($0.value) }),
              let latin = two.applyingTransform(.mandarinToLatin, reverse: false)?
                .applyingTransform(.stripDiacritics, reverse: false)?.lowercased() else { return false }
        let syllables = latin.split(separator: " ").map(String.init)
        guard syllables.count == 2 else { return false }
        return ["bo", "po", "wo", "bao", "bu", "mo", "bou"].contains(syllables[0])
            && ["bi", "pi", "bie", "bin"].contains(syllables[1])
    }

    private static func trimmed(_ s: Substring) -> Substring {
        var s = s
        while let first = s.unicodeScalars.first, separators.contains(first) { s = s.dropFirst() }
        return s
    }
}
