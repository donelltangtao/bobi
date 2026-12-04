import Foundation

// Standalone checks for ParaformerText. Not part of the app target.
//   swiftc -parse-as-library -o /tmp/paraformer-text-tests \
//     Bobi/Sources/App/ParaformerText.swift Bobi/Tests/ParaformerTextTests.swift && /tmp/paraformer-text-tests

@main
struct ParaformerTextTests {
    static func main() {
        var failed = 0
        func check(_ label: String, _ ok: Bool, _ detail: String = "") {
            if ok { print("  ✓ \(label)") } else { failed += 1; print("  ✗ \(label) \(detail)") }
        }
        let sr = ParaformerText.sampleRate

        // Joining phrases
        let a = ParaformerText.join(["今天天气很好", "我们下午三点开会", "你明天有空吗"], pauses: [0.3, 0.8, 0])
        check("comma, stop, question", a == "今天天气很好，我们下午三点开会。你明天有空吗？", a)
        check("single phrase ends", ParaformerText.join(["好的"], pauses: [0]) == "好的。")
        check("empty phrases skipped", ParaformerText.join(["你好", "", "再见"], pauses: [0.3, 0.3, 0]) == "你好，再见。")
        let latin = ParaformerText.join(["用Claude", "Code写"], pauses: [0.2, 0])
        check("space between latin words across phrases", latin == "用Claude，Code写。", latin)
        check("no double punctuation", ParaformerText.join(["对吗？", "好"], pauses: [0.8, 0]) == "对吗？好。")
        check("nothing", ParaformerText.join([], pauses: []) == "")

        // Phrases from audio: speech (a tone) with silences of 0.3 s and 0.8 s
        func tone(_ seconds: Double) -> [Float] { (0..<Int(seconds * Double(sr))).map { Float(sin(Double($0) * 0.2)) * 0.5 } }
        func quiet(_ seconds: Double) -> [Float] { [Float](repeating: 0.001, count: Int(seconds * Double(sr))) }
        let audio = quiet(0.2) + tone(1.0) + quiet(0.3) + tone(1.5) + quiet(0.8) + tone(0.7) + quiet(0.3)
        let ph = ParaformerText.phrases(audio)
        check("three phrases", ph.count == 3, "\(ph.count)")
        if ph.count == 3 {
            check("first pause ≈ 0.3 s", abs(ph[0].pauseAfter - 0.3) < 0.08, "\(ph[0].pauseAfter)")
            check("second pause ≈ 0.8 s", abs(ph[1].pauseAfter - 0.8) < 0.08, "\(ph[1].pauseAfter)")
            check("last has no pause", ph[2].pauseAfter == 0)
            check("phrases keep their speech", ph[0].range.contains(Int(0.7 * Double(sr))) && ph[2].range.contains(Int(4.2 * Double(sr))))
        }
        let blip = quiet(0.2) + tone(1.0) + quiet(0.08) + tone(1.0) + quiet(0.2)
        check("a tiny gap doesn't split", ParaformerText.phrases(blip).count == 1, "\(ParaformerText.phrases(blip).count)")
        check("silence only", ParaformerText.phrases(quiet(2)).isEmpty || ParaformerText.phrases(quiet(2)).count <= 1)

        // Long speech is cut under 24 s
        let long = tone(50)
        let lp = ParaformerText.phrases(long)
        check("long speech cut", lp.count >= 3 && lp.allSatisfy { $0.range.count <= sr * 24 }, "\(lp.map { $0.range.count })")

        // Splitting a whole stretch by the phrases' counts
        let toks = ["今","天","天","气","很","好","我","们","开","会"]
        check("split by counts", ParaformerText.split(toks, counts: [6, 4]) == ["今天天气很好", "我们开会"])
        check("split scaled", ParaformerText.split(toks, counts: [5, 5]) == ["今天天气很", "好我们开会"])
        check("split uneven totals", ParaformerText.split(toks, counts: [3, 2]).joined() == toks.joined())
        let snapped = ParaformerText.split(["我","们","三","点","开","会","你","明","天","有","空","吗"],
                                           phrases: [["我","们","点","开","会"], ["你","明","天","有","空","吗"]])
        check("cut snaps to the matching characters", snapped == ["我们三点开会", "你明天有空吗"], "\(snapped)")
        check("glue latin", ParaformerText.glue(["用", "Claude", "Code", "写"]) == "用Claude Code写")
        let g = ParaformerText.groups([.init(range: 0..<sr*10, pauseAfter: 0.3), .init(range: sr*10..<sr*20, pauseAfter: 0.3),
                                       .init(range: sr*20..<sr*30, pauseAfter: 0)])
        check("groups under 24 s", g.map(\.count) == [2, 1], "\(g.map(\.count))")

        print(failed == 0 ? "All Paraformer text checks passed." : "\(failed) check(s) failed.")
        exit(failed == 0 ? 0 : 1)
    }
}
