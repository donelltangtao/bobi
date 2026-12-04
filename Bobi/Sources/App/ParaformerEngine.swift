import AVFoundation
@preconcurrency import FluidAudio
import Foundation

/// Paraformer-large (zh), from Alibaba's FunASR, run on the Neural Engine by FluidAudio: Bobi's
/// own model for Mandarin (Parakeet knows only European languages). Downloaded once, the int8
/// weights only (≈ 210 MB), into ModelStore.root (Settings → Models), then everything stays on this Mac.
///
/// It writes no punctuation and takes ~30 s at most per call: ParaformerText cuts long audio at
/// its pauses and punctuates between the phrases from the length of each pause.
@MainActor
final class Paraformer: ObservableObject {
    static let shared = Paraformer()

    @Published private(set) var state: Parakeet.State = .missing
    private var loading: Task<ParaformerManager, Error>?

    nonisolated static let precision: ParaformerPrecision = .int8
    nonisolated static let repo: Repo = .paraformerLargeZh

    nonisolated static var directory: URL {
        Parakeet.modelsRoot.appendingPathComponent(repo.folderName, isDirectory: true)
    }

    nonisolated static var installed: Bool {
        ParaformerModels.modelsExist(at: directory, precision: precision)
    }

    /// What is fetched: the int8 encoder and decoder, the preprocessor, the CIF predictor, the vocabulary.
    nonisolated private static var modelFolders: [String] {
        [ModelNames.ParaformerZh.preprocessorFile, ModelNames.ParaformerZh.encoderInt8File,
         ModelNames.ParaformerZh.cifAlphasFile, ModelNames.ParaformerZh.decoderInt8File]
    }

    var isReady: Bool { state == .ready }

    private init() { refresh() }

    func refresh() {
        if !Parakeet.isSupported { state = .unsupported; return }
        state = Self.installed ? .ready : .missing
    }

    /// Settings → Download, or the first dictation in Chinese.
    func download() {
        guard Parakeet.isSupported else { return }
        if case .downloading = state { return }
        state = .downloading(0)
        Task { @MainActor in
            do {
                try await Self.fetchModels { fraction in
                    Task { @MainActor in
                        if case .downloading(let shown) = Paraformer.shared.state, fraction > shown {
                            Paraformer.shared.state = .downloading(fraction)
                        }
                    }
                }
                state = Self.installed ? .ready : .failed("incomplete download")
                appendAppLog("bobi.log", "[Paraformer] models downloaded")
                if state == .ready { _ = try? await manager() }
            } catch {
                appendAppLog("bobi.log", "[Paraformer] download failed: \(error.localizedDescription)")
                state = .failed(error.localizedDescription)
            }
        }
    }

    nonisolated private static func fetchModels(progress: @escaping @Sendable (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let folders = modelFolders
        try await ModelStore.withEachHost { host in
            for (i, folder) in folders.enumerated() {
                try await ModelHub.download(repo, subdirectory: folder, to: directory, progressHandler: { update in
                    progress((Double(i) + update.fractionCompleted) / Double(folders.count + 1))
                })
            }
            guard let vocab = URL(string: "\(host)/\(repo.rawValue)/resolve/main/\(ModelNames.ParaformerZh.vocabularyFile)") else {
                throw ModelStoreError.noSource
            }
            let data = try await ModelHub.fetchFile(from: vocab, description: "Paraformer vocabulary")
            try data.write(to: directory.appendingPathComponent(ModelNames.ParaformerZh.vocabularyFile))
            // The Notetaker's speaker diarizer (small), so notes in Chinese work offline too.
            try await Parakeet.prepareDiarizer()
        }
        progress(1)
    }

    /// Settings → Remove.
    func remove() {
        loading?.cancel()
        loading = nil
        try? FileManager.default.removeItem(at: Self.directory)
        refresh()
    }

    /// Loads Paraformer once; later calls get the same instance.
    /// The models moved (Settings → Models → Location): load them again from there.
    func reload() {
        loading = nil
        refresh()
    }

    func manager() async throws -> ParaformerManager {
        if let loading { return try await loading.value }
        let task = Task<ParaformerManager, Error> {
            ParaformerManager(models: try ParaformerModels.load(from: Self.directory, precision: Self.precision))
        }
        loading = task
        do {
            return try await task.value
        } catch {
            loading = nil
            throw error
        }
    }

    func preload() {
        guard state == .ready, loading == nil else { return }
        Task { @MainActor in _ = try? await manager() }
    }

    /// 16 kHz mono samples → punctuated Chinese text.
    func transcribe(_ samples: [Float]) async throws -> String {
        let words = try await timedWords(samples)
        return ParaformerText.glue(words.map(\.text))
    }

    /// 16 kHz mono samples → each character (or English word) with its time, the punctuation
    /// attached to the character before it. The Notetaker gives them to the voices by time.
    ///
    /// The silences in the audio make the phrases; each phrase is written alone only to count
    /// its characters, and the whole stretch is written at once (more accurate: a phrase alone
    /// lacks context), then cut by those counts.
    func timedWords(_ samples: [Float]) async throws -> [TimedWord] {
        let asr = try await manager()
        let lead = 1_600   // a little silence on both ends keeps the first and last characters
        func tokens(_ range: Range<Int>) async throws -> [TimestampedSegment] {
            var audio = [Float](repeating: 0, count: lead)
            audio.append(contentsOf: samples[range])
            audio.append(contentsOf: [Float](repeating: 0, count: 3_200))
            return try await asr.transcribeWithTimestamps(audio: audio)
        }
        let rate = Double(ParaformerText.sampleRate)
        // An hour of audio takes a moment to scan: not on the main thread.
        let phrases = await Task.detached(priority: .userInitiated) { ParaformerText.phrases(samples) }.value
        let groups = ParaformerText.groups(phrases)
        var words: [TimedWord] = []
        for (g, group) in groups.enumerated() {
            guard let first = group.first, let last = group.last else { continue }
            let offset = Double(first.range.lowerBound - lead) / rate
            let whole = try await tokens(first.range.lowerBound..<last.range.upperBound)
            var cuts = [whole.count]
            if group.count > 1 {
                var alone: [[String]] = []
                for phrase in group { alone.append(try await tokens(phrase.range).map(\.text)) }
                cuts = ParaformerText.cuts(whole.map(\.text), phrases: alone)
            }
            var start = 0
            for (p, end) in cuts.enumerated() {
                defer { start = end }
                guard end > start else { continue }
                // Paraformer's times drift around pauses: each word is kept inside its phrase.
                let lo = Double(group[p].range.lowerBound) / rate, hi = Double(group[p].range.upperBound) / rate
                var phraseWords = whole[start..<end].map {
                    let from = min(max(offset + Double($0.startTime), lo), hi)
                    return TimedWord(text: $0.text.replacingOccurrences(of: "@@", with: ""),
                                     start: from, end: min(max(offset + Double($0.endTime), from), hi))
                }
                let text = phraseWords.map(\.text).joined()
                let isLast = g == groups.count - 1 && p == cuts.count - 1
                phraseWords[phraseWords.count - 1].text += ParaformerText.mark(after: text, pause: group[p].pauseAfter,
                                                                               isLast: isLast)
                words.append(contentsOf: phraseWords)
            }
        }
        return words
    }
}

// MARK: - Bobi --transcribe-file

/// One audio file through Bobi's own model, from the command line (AppDelegate).
@MainActor
enum TranscribeFileCommand {
    static func run(path: String, engine: String) async {
        func say(_ line: String) {
            print(line)
            appendAppLog("bobi.log", "[transcribe-file] \(line)")
        }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        do {
            if CommandLine.arguments.contains("--notes") {
                // The Notetaker's path on one recording: words, voices, lines.
                let started = Date()
                let words = try await NoteTaker.words(in: url)
                let turns = NoteBuilder.mergingFragments(try await NoteTaker.diarize(url))
                let built = NoteBuilder.buildRoom(words: words, turns: turns, personName: NoteTaker.personName)
                for line in built.lines {
                    let name = built.speakers.first { $0.id == line.speaker }?.name ?? line.speaker
                    say(String(format: "[%@] %@: %@", NoteBuilder.clock(line.start), name, line.text))
                }
                say(String(format: "notes (%@) in %.1fs", NoteTaker.speechModel.rawValue, Date().timeIntervalSince(started)))
                return
            }
            let samples = try AudioConverter(sampleRate: 16_000).resampleAudioFile(url)
            let started = Date()
            let text: String
            if engine == "parakeet" {
                text = try await Parakeet.shared.transcribe(samples)
            } else {
                if !Paraformer.installed {
                    say("downloading Paraformer…")
                    Paraformer.shared.download()
                    while case .downloading = Paraformer.shared.state { try await Task.sleep(for: .milliseconds(300)) }
                    guard Paraformer.shared.isReady else { say("download failed: \(Paraformer.shared.state)"); return }
                }
                text = try await Paraformer.shared.transcribe(samples)
                if CommandLine.arguments.contains("--tokens") {
                    let asr = try await Paraformer.shared.manager()
                    var audio = samples
                    audio.append(contentsOf: [Float](repeating: 0, count: 3_200))
                    for t in try await asr.transcribeWithTimestamps(audio: audio) {
                        say(String(format: "  %@ %.2f–%.2f", t.text, t.startTime, t.endTime))
                    }
                }
            }
            if CommandLine.arguments.contains("--command") {
                // What dictation would do with these words: a to-do, or paste them.
                if case .addTodo(let todo)? = SpokenCommand.parse(text) {
                    let p = CalendarEngine.parseTodo(todo)
                    say("to-do: \(p.title) | day +\(p.dayOffset) | \(p.hour.map { String(format: "%02d:%02d", $0, p.minute) } ?? "no time")")
                } else {
                    say("dictation (pasted)")
                }
            }
            let seconds = Double(samples.count) / 16_000
            say(String(format: "%@ %.1fs audio in %.2fs: %@", engine, seconds, Date().timeIntervalSince(started), text))
        } catch {
            say("failed: \(error.localizedDescription)")
        }
    }
}
