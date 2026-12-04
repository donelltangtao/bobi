import Foundation

// MARK: - Paraformer: cutting audio into phrases, and punctuating between them
//
// Pure functions (no CoreML, no AppKit), checked by Bobi/Tests/ParaformerTextTests.swift.
// Paraformer-large (zh) writes no punctuation and takes at most ~30 s per call. Its per-character
// timestamps drift by a character around pauses, so Bobi doesn't punctuate from them: it finds
// the silences in the audio, writes each phrase on its own only to count its characters, writes
// the whole stretch at once (more accurate: a phrase alone lacks context), splits that text by
// those counts, and puts "，" between phrases after a short pause and "。" / "？" after a long one.

enum ParaformerText {

    static let sampleRate = 16_000

    /// A stretch of speech, and the silence after it (seconds; 0 for the last one).
    struct Phrase: Equatable, Sendable {
        let range: Range<Int>
        let pauseAfter: Double
    }

    // MARK: Phrases

    /// Splits 16 kHz mono `samples` at their silences: a 20 ms window is silent below
    /// max(3 × the noise floor, 5 % of the loudest window), and a silence counts from `minSilence`.
    /// Phrases longer than `maxSeconds` are cut again at their quietest point (`chunks`).
    static func phrases(_ samples: [Float], minSilence: Double = 0.15, maxSeconds: Double = 24) -> [Phrase] {
        let win = sampleRate / 50
        guard samples.count >= win else { return samples.isEmpty ? [] : [Phrase(range: 0..<samples.count, pauseAfter: 0)] }
        var rms: [Float] = []
        rms.reserveCapacity(samples.count / win)
        var i = 0
        while i + win <= samples.count {
            var e: Float = 0
            for j in i..<(i + win) { e += samples[j] * samples[j] }
            rms.append((e / Float(win)).squareRoot())
            i += win
        }
        let sorted = rms.sorted()
        let floor = sorted[sorted.count / 10]
        let peak = sorted.last ?? 0
        guard peak > 0 else { return [] }
        // Capped at 30 % of the peak so speech with no silence in it isn't taken for noise.
        let threshold = max(peak * 0.05, min(floor * 3, peak * 0.3))
        let minWindows = Int((minSilence * 50).rounded(.up))

        // Speech windows, with silences shorter than minSilence bridged.
        var spans: [(start: Int, end: Int)] = []   // in windows, end exclusive
        var w = 0
        while w < rms.count {
            guard rms[w] >= threshold else { w += 1; continue }
            let start = w
            var end = w + 1
            var quiet = 0
            var k = w + 1
            while k < rms.count {
                if rms[k] >= threshold { end = k + 1; quiet = 0 } else {
                    quiet += 1
                    if quiet >= minWindows { break }
                }
                k += 1
            }
            spans.append((start, end))
            w = max(end, k)
        }
        guard !spans.isEmpty else { return [] }

        var out: [Phrase] = []
        for (n, span) in spans.enumerated() {
            // Up to 0.25 s of the silence on each side (half of it when it is shorter) keeps the
            // first and last syllables whole without taking in the next phrase.
            let before = n > 0 ? (span.start - spans[n - 1].end) / 2 : 12
            let after = n + 1 < spans.count ? (spans[n + 1].start - span.end) / 2 : 12
            let lo = max(0, (span.start - min(12, before)) * win)
            let hi = min(samples.count, (span.end + min(12, after)) * win)
            let pause = n + 1 < spans.count ? Double(spans[n + 1].start - span.end) / 50 : 0
            let pieces = chunks(samples, in: lo..<hi, maxSeconds: maxSeconds)
            for (p, piece) in pieces.enumerated() {
                out.append(Phrase(range: piece, pauseAfter: p == pieces.count - 1 ? pause : 0.2))
            }
        }
        return out
    }

    /// Cuts `range` of `samples` into pieces of at most `maxSeconds`, each cut at the quietest
    /// 0.2 s between `minSeconds` and `maxSeconds` into the piece.
    static func chunks(_ samples: [Float], in range: Range<Int>? = nil, maxSeconds: Double = 24,
                       minSeconds: Double = 12) -> [Range<Int>] {
        let range = range ?? 0..<samples.count
        let maxLen = Int(maxSeconds * Double(sampleRate))
        let minLen = Int(minSeconds * Double(sampleRate))
        let window = sampleRate / 5
        var out: [Range<Int>] = []
        var start = range.lowerBound
        while range.upperBound - start > maxLen {
            var best = start + maxLen
            var bestEnergy = Float.greatestFiniteMagnitude
            var w = start + minLen
            while w + window <= start + maxLen {
                var e: Float = 0
                var i = w
                while i < w + window { e += samples[i] * samples[i]; i += 4 }
                if e < bestEnergy { bestEnergy = e; best = w + window / 2 }
                w += window / 2
            }
            out.append(start..<best)
            start = best
        }
        if start < range.upperBound { out.append(start..<range.upperBound) }
        return out
    }

    /// Consecutive phrases grouped into stretches of at most `maxSeconds`, written in one call each.
    static func groups(_ phrases: [Phrase], maxSeconds: Double = 24) -> [[Phrase]] {
        let maxLen = Int(maxSeconds * Double(sampleRate))
        var out: [[Phrase]] = []
        var current: [Phrase] = []
        for phrase in phrases {
            if let first = current.first, phrase.range.upperBound - first.range.lowerBound > maxLen {
                out.append(current)
                current = []
            }
            current.append(phrase)
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    /// The tokens of a whole stretch, split into the phrases written alone: each cut goes where
    /// the phrases' lengths put it, moved by up to two tokens to where the phrase's last token
    /// and the next one's first token match (a phrase alone may have lost or gained a character).
    static func split(_ tokens: [String], phrases: [[String]]) -> [String] {
        var start = 0
        return cuts(tokens, phrases: phrases).map { end in
            defer { start = end }
            return glue(Array(tokens[start..<end]))
        }
    }

    /// Where each phrase ends among the whole stretch's tokens (the last is `tokens.count`).
    static func cuts(_ tokens: [String], phrases: [[String]]) -> [Int] {
        guard !phrases.isEmpty else { return [] }
        let counts = phrases.map(\.count)
        let total = counts.reduce(0, +)
        guard total > 0 else { return phrases.map { _ in tokens.count } }
        var out: [Int] = []
        var start = 0
        var running = 0
        for (i, count) in counts.enumerated() {
            running += count
            var end = tokens.count
            if i < counts.count - 1 {
                let guess = Int((Double(running) * Double(tokens.count) / Double(total)).rounded())
                var best = guess
                var bestScore = Int.min
                for cut in max(start, guess - 2)...max(start, min(tokens.count, guess + 2)) {
                    var score = -abs(cut - guess)
                    if cut > 0, cut <= tokens.count, tokens[cut - 1] == phrases[i].last { score += 3 }
                    if cut < tokens.count, tokens[cut] == phrases[i + 1].first { score += 3 }
                    if score > bestScore { bestScore = score; best = cut }
                }
                end = min(tokens.count, max(start, best))
            }
            out.append(end)
            start = end
        }
        return out
    }

    /// The same, from the phrases' lengths only.
    static func split(_ tokens: [String], counts: [Int]) -> [String] {
        split(tokens, phrases: counts.map { [String](repeating: "", count: $0) })
    }

    /// Paraformer's tokens as text: characters run together, a space between Latin words.
    static func glue(_ tokens: [String]) -> String {
        var out = ""
        for raw in tokens {
            let token = raw.replacingOccurrences(of: "@@", with: "").trimmingCharacters(in: .whitespaces)
            guard !token.isEmpty else { continue }
            if let last = out.last, isLatin(last), let first = token.first, isLatin(first) { out += " " }
            out += token
        }
        return out
    }

    // MARK: Punctuation

    /// Words that end a question in Mandarin.
    static let questionEndings: Set<Character> = ["吗", "呢", "嘛", "么"]

    /// The phrases' texts, punctuated from the pauses between them: "，" after a short one,
    /// "。" / "？" after one of `stop` seconds or more, and at the end.
    static func join(_ texts: [String], pauses: [Double], stop: Double = 0.6) -> String {
        var out = ""
        let items = Array(zip(texts, pauses))
        for (i, (raw, pause)) in items.enumerated() {
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if let last = out.last, isLatin(last), let first = text.first, isLatin(first) { out += " " }
            out += text
            let isLast = !items[(i + 1)...].contains { !$0.0.trimmingCharacters(in: .whitespaces).isEmpty }
            out += mark(after: out, pause: pause, isLast: isLast, stop: stop)
        }
        return out
    }

    /// The punctuation after `text`: "，" after a short pause, "。" / "？" after a long one or at
    /// the end, nothing when it already ends with punctuation.
    static func mark(after text: String, pause: Double, isLast: Bool, stop: Double = 0.6) -> String {
        isLast || pause >= stop ? sentenceEnd(text) : comma(text)
    }

    private static func sentenceEnd(_ text: String) -> String {
        guard let last = text.last, !"，。？！、,.?!".contains(last) else { return "" }
        return questionEndings.contains(last) ? "？" : "。"
    }

    private static func comma(_ text: String) -> String {
        guard let last = text.last, !"，。？！、,.?!".contains(last) else { return "" }
        return "，"
    }

    private static func isLatin(_ c: Character) -> Bool {
        c.isASCII && (c.isLetter || c.isNumber)
    }
}
