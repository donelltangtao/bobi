@preconcurrency import FluidAudio
import Foundation

// MARK: - Where Bobi's speech models come from, and where they are kept
//
// Settings → Dictation → Models. Both choices are the user's: someone in mainland China can't
// always reach Hugging Face, and 200 MB–900 MB of models may belong on another disk.

/// Where the models are downloaded from.
enum ModelSource: String, CaseIterable, Identifiable, Sendable {
    /// Hugging Face, then its mirror hf-mirror.com when Hugging Face can't be reached.
    case automatic
    case huggingFace
    /// hf-mirror.com, a public mirror of Hugging Face reachable from mainland China.
    case mirror
    /// Any server laid out like Hugging Face (`<base>/<owner>/<repo>/resolve/main/<file>`), e.g. a company's own.
    case custom

    var id: String { rawValue }

    static let huggingFaceURL = "https://huggingface.co"
    static let mirrorURL = "https://hf-mirror.com"

    /// The servers to try, in order. Pure; checked by ModelStoreTests.
    static func hosts(for source: ModelSource, custom: String) -> [String] {
        switch source {
        case .automatic:   return [huggingFaceURL, mirrorURL]
        case .huggingFace: return [huggingFaceURL]
        case .mirror:      return [mirrorURL]
        case .custom:
            guard let url = normalised(custom) else { return [] }
            return [url]
        }
    }

    /// "hf.example.com/" → "https://hf.example.com"; nil if it isn't an http(s) address.
    static func normalised(_ text: String) -> String? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s), let host = url.host, !host.isEmpty,
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return s
    }
}

enum ModelStore {
    static let sourceKey = "bobi.models.source"
    static let customURLKey = "bobi.models.customURL"
    static let folderKey = "bobi.models.folder"

    /// The name of Bobi's own folder inside the one the user picks, so removing models never
    /// touches anything else in it.
    static let folderName = "Bobi Models"

    static var defaultRoot: URL {
        HookServer.supportDir.appendingPathComponent("Models", isDirectory: true)
    }

    /// Where every model lives: Application Support/Bobi/Models, or "<picked folder>/Bobi Models".
    static var root: URL {
        if let path = UserDefaults.standard.string(forKey: folderKey), !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent(folderName, isDirectory: true)
        }
        return defaultRoot
    }

    /// The folder the user picked, or nil for the default.
    static var pickedFolder: URL? {
        guard let path = UserDefaults.standard.string(forKey: folderKey), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    static var source: ModelSource {
        ModelSource(rawValue: UserDefaults.standard.string(forKey: sourceKey) ?? "") ?? .automatic
    }

    static var customURL: String {
        UserDefaults.standard.string(forKey: customURLKey) ?? ""
    }

    static var hosts: [String] { ModelSource.hosts(for: source, custom: customURL) }

    /// Runs `body` with FluidAudio pointed at each server in turn until one works.
    static func withEachHost(_ body: (String) async throws -> Void) async throws {
        let hosts = self.hosts
        guard !hosts.isEmpty else { throw ModelStoreError.noSource }
        var lastError: Error = ModelStoreError.noSource
        for host in hosts {
            ModelRegistry.baseURL = host
            do {
                try await body(host)
                appendAppLog("bobi.log", "[Models] downloaded from \(host)")
                return
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                appendAppLog("bobi.log", "[Models] \(host) failed: \(error.localizedDescription)")
                lastError = error
            }
        }
        throw lastError
    }

    /// Moves every model from `old` into `new` (another disk is fine: it is copied, then removed).
    static func move(from old: URL, to new: URL) throws {
        let fm = FileManager.default
        guard old.standardizedFileURL != new.standardizedFileURL else { return }
        try fm.createDirectory(at: new, withIntermediateDirectories: true)
        guard fm.fileExists(atPath: old.path) else { return }
        for item in try fm.contentsOfDirectory(at: old, includingPropertiesForKeys: nil) {
            let target = new.appendingPathComponent(item.lastPathComponent)
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.moveItem(at: item, to: target)
        }
        try? fm.removeItem(at: old)
    }
}

enum ModelStoreError: LocalizedError {
    case noSource
    case moving(String)

    var errorDescription: String? {
        switch self {
        case .noSource: return String(localized: "models.error.no-source")
        case .moving(let detail): return detail
        }
    }
}

// MARK: - Settings

/// The two choices as Settings shows them.
@MainActor
final class ModelSettings: ObservableObject {
    static let shared = ModelSettings()

    @Published var source: ModelSource = ModelStore.source {
        didSet { UserDefaults.standard.set(source.rawValue, forKey: ModelStore.sourceKey) }
    }
    @Published var customURL: String = ModelStore.customURL {
        didSet { UserDefaults.standard.set(customURL, forKey: ModelStore.customURLKey) }
    }
    @Published private(set) var root: URL = ModelStore.root
    @Published private(set) var moving = false
    @Published private(set) var moveError: String?

    var isDefaultFolder: Bool { ModelStore.pickedFolder == nil }
    var customURLIsValid: Bool { ModelSource.normalised(customURL) != nil }

    /// Something is being downloaded: the folder can't change under it.
    var busy: Bool {
        if moving { return true }
        if case .downloading = Parakeet.shared.state { return true }
        if case .downloading = Paraformer.shared.state { return true }
        return false
    }

    /// Keeps the models in "<folder>/Bobi Models" (nil: back to Application Support), moving
    /// the ones already downloaded.
    func useFolder(_ folder: URL?) {
        guard !busy else { return }
        let old = ModelStore.root
        let new = folder.map { $0.appendingPathComponent(ModelStore.folderName, isDirectory: true) } ?? ModelStore.defaultRoot
        guard old.standardizedFileURL != new.standardizedFileURL else { return }
        moving = true
        moveError = nil
        Task.detached(priority: .userInitiated) {
            let result: Result<Void, Error> = Result { try ModelStore.move(from: old, to: new) }
            await MainActor.run {
                switch result {
                case .success:
                    UserDefaults.standard.set(folder?.path ?? "", forKey: ModelStore.folderKey)
                    appendAppLog("bobi.log", "[Models] moved to \(new.path)")
                case .failure(let error):
                    self.moveError = error.localizedDescription
                    appendAppLog("bobi.log", "[Models] move failed: \(error.localizedDescription)")
                }
                self.root = ModelStore.root
                self.moving = false
                Parakeet.shared.reload()
                Paraformer.shared.reload()
            }
        }
    }
}
