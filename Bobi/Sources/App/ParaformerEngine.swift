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
        let asr = try await manager()
        // A little silence on both ends keeps the first and last characters.
        func tokens(_ range: Range<Int>) async throws -> [String] {
            var audio = [Float](repeating: 0, count: 1_600)
            audio.append(contentsOf: samples[range])
            audio.append(contentsOf: [Float](repeating: 0, count: 3_200))
            return try await asr.transcribeWithTimestamps(audio: audio).map(\.text)
        }
        let phrases = ParaformerText.phrases(samples)
        var texts: [String] = []
        for group in ParaformerText.groups(phrases) {
            guard let first = group.first, let last = group.last else { continue }
            let whole = try await tokens(first.range.lowerBound..<last.range.upperBound)
            if group.count == 1 { texts.append(ParaformerText.glue(whole)); continue }
            var alone: [[String]] = []
            for phrase in group { alone.append(try await tokens(phrase.range)) }
            texts.append(contentsOf: ParaformerText.split(whole, phrases: alone))
        }
        return ParaformerText.join(texts, pauses: phrases.map(\.pauseAfter))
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
            let seconds = Double(samples.count) / 16_000
            say(String(format: "%@ %.1fs audio in %.2fs: %@", engine, seconds, Date().timeIntervalSince(started), text))
        } catch {
            say("failed: \(error.localizedDescription)")
        }
    }
}
