import AppKit
import Foundation

// MARK: - Crew: starting the user's agents
//
// Gemini CLI speaks ACP itself (`gemini --acp`). Claude Code and Codex go through their
// official adapters, installed once with npm into ~/Library/Application Support/Bobi/Crew/
// adapters (without their own copy of the agent: they run the claude and codex the user already
// has, signed in with the user's own account, through CLAUDE_CODE_EXECUTABLE and CODEX_PATH).
// Bobi reads no credential.

struct CrewAgentLauncher: CrewLauncher {
    static var support: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Bobi", isDirectory: true)
    }
    static var adapters: URL { support.appendingPathComponent("Crew/adapters", isDirectory: true) }
    static var socketPath: String { support.appendingPathComponent("crew.sock").path }
    /// The long-term memory every Crew shares: the MCP memory server's knowledge graph.
    static var memoryFile: URL { support.appendingPathComponent("Crew/memory.jsonl") }
    /// The MCP memory server (Apache-2.0, modelcontextprotocol/servers), installed with the adapters.
    static let memoryPackage = "@modelcontextprotocol/server-memory@2.2.2"
    static var memoryScript: URL {
        adapters.appendingPathComponent("node_modules/@modelcontextprotocol/server-memory/dist/index.js")
    }
    static var memoryInstalled: Bool { FileManager.default.fileExists(atPath: memoryScript.path) }

    /// The adapter's entry script, once installed.
    static func adapterScript(_ kind: CrewAgentKind) -> URL? {
        guard let package = kind.adapterPackage else { return nil }
        let name = package.split(separator: "@").first.map { "@\($0)" } ?? package
        return adapters.appendingPathComponent("node_modules/\(name)/dist/index.js")
    }

    /// Whether the agent can be started now (its tool installed, its adapter too).
    static func isReady(_ kind: CrewAgentKind) -> Bool {
        guard CLILocator.shared.isInstalled(kind.cli) else { return false }
        guard let script = adapterScript(kind) else { return true }
        return FileManager.default.fileExists(atPath: script.path)
    }

    static func needsAdapter(_ kind: CrewAgentKind) -> Bool {
        guard let script = adapterScript(kind) else { return false }
        return !FileManager.default.fileExists(atPath: script.path)
    }

    /// Node, found next to the user's npm-installed tools or in the usual places.
    static func node() -> String? {
        let fm = FileManager.default
        var dirs: [String] = []
        for cli in [SubscriptionCLI.claude, .codex, .gemini] {
            if let path = CLILocator.shared.path(cli) {
                let resolved = (try? fm.destinationOfSymbolicLink(atPath: path)).map {
                    URL(fileURLWithPath: $0, relativeTo: URL(fileURLWithPath: path).deletingLastPathComponent()).path
                } ?? path
                dirs.append((path as NSString).deletingLastPathComponent)
                dirs.append((resolved as NSString).deletingLastPathComponent)
            }
        }
        let home = fm.homeDirectoryForCurrentUser.path
        dirs += ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.volta/bin", "\(home)/.local/bin"]
        let nvm = "\(home)/.nvm/versions/node"
        if let versions = try? fm.contentsOfDirectory(atPath: nvm) {
            dirs += versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { "\(nvm)/\($0)/bin" }
        }
        return dirs.map { "\($0)/node" }.first { fm.isExecutableFile(atPath: $0) }
    }

    /// The environment every agent gets: the user's, with Node's folder on PATH and the Mac's
    /// web proxy (an app opened from the Finder doesn't inherit the shell's HTTPS_PROXY).
    static func environment(node: String) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env.removeValue(forKey: "CLAUDECODE")
        env["PATH"] = ([(node as NSString).deletingLastPathComponent, "/opt/homebrew/bin", "/usr/local/bin"]
                       + [env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        env["NO_COLOR"] = "1"
        if env["HTTPS_PROXY"] == nil && env["https_proxy"] == nil,
           let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any],
           (settings[kCFNetworkProxiesHTTPSEnable as String] as? Int) == 1,
           let host = settings[kCFNetworkProxiesHTTPSProxy as String] as? String,
           let port = settings[kCFNetworkProxiesHTTPSPort as String] as? Int {
            let proxy = "http://\(host):\(port)"
            env["HTTPS_PROXY"] = proxy
            env["HTTP_PROXY"] = proxy
            env["NO_PROXY"] = env["NO_PROXY"] ?? "localhost,127.0.0.1,::1,.local"
        }
        return env
    }

    func connection(for member: CrewMember, crew: Crew) throws -> ACPConnection {
        let kind = member.kind
        guard let tool = CLILocator.shared.path(kind.cli) else {
            throw ACPError(code: -1, message: String(format: String(localized: "crew.error.not-installed %@",
                defaultValue: "%@ isn't installed on this Mac."), kind.displayName))
        }
        guard let node = Self.node() else {
            throw ACPError(code: -1, message: String(localized: "crew.error.no-node", defaultValue: "Node.js wasn't found."))
        }
        var env = Self.environment(node: node)
        let folder = URL(fileURLWithPath: crew.folder, isDirectory: true)
        switch kind {
        case .gemini:
            // The Crew's folder is one the user picked: Gemini may work there.
            env["GEMINI_CLI_TRUST_WORKSPACE"] = "true"
            return ACPConnection(executable: URL(fileURLWithPath: tool), arguments: ["--acp"],
                                 environment: env, directory: folder)
        case .claude, .codex:
            guard let script = Self.adapterScript(kind), FileManager.default.fileExists(atPath: script.path) else {
                throw ACPError(code: -1, message: String(format: String(localized: "crew.error.no-adapter %@",
                    defaultValue: "The connector for %@ isn't installed yet."), kind.displayName))
            }
            if kind == .claude { env["CLAUDE_CODE_EXECUTABLE"] = tool } else { env["CODEX_PATH"] = tool }
            return ACPConnection(executable: URL(fileURLWithPath: node), arguments: [script.path],
                                 environment: env, directory: folder)
        }
    }

    func servers(for member: CrewMember, crew: Crew, token: String) -> [JSONValue] {
        guard let node = Self.node() else { return [] }
        var list: [JSONValue] = []
        if let script = Bundle.main.url(forResource: "crew-mcp", withExtension: "mjs") {
            list.append(ACPAgent.stdioServer(name: "crew", command: node, args: [script.path], env: [
                "BOBI_CREW_SOCKET": Self.socketPath,
                "BOBI_CREW_ID": crew.id.uuidString,
                "BOBI_CREW_TOKEN": token,
                "BOBI_CREW_MEMBER": member.id.uuidString,
                "BOBI_CREW_ROLE": member.isLead ? "lead" : "member",
            ]))
        }
        if crew.usesMemory && Self.memoryInstalled {
            list.append(ACPAgent.stdioServer(name: "memory", command: node, args: [Self.memoryScript.path],
                                             env: ["MEMORY_FILE_PATH": Self.memoryFile.path]))
        }
        return list
    }

    /// Claude Code asks before every MCP tool: the Crew's own tools and its memory are allowed.
    func sessionMeta(for member: CrewMember) -> JSONValue? {
        guard member.kind == .claude else { return nil }
        return .object(["claudeCode": .object(["options": .object([
            "allowedTools": .array([.string("mcp__crew"), .string("mcp__memory")]),
        ])])])
    }

    /// Installs the adapters the kinds need (npm, without the agents' own binaries).
    static func installAdapters(_ kinds: [CrewAgentKind], memory: Bool = true) async throws {
        var packages = kinds.filter(needsAdapter).compactMap(\.adapterPackage)
        if memory && !memoryInstalled { packages.append(memoryPackage) }
        guard !packages.isEmpty else { return }
        guard let node = node() else {
            throw ACPError(code: -1, message: String(localized: "crew.error.no-node", defaultValue: "Node.js wasn't found."))
        }
        let npm = ((node as NSString).deletingLastPathComponent as NSString).appendingPathComponent("npm")
        guard FileManager.default.isExecutableFile(atPath: npm) else {
            throw ACPError(code: -1, message: String(localized: "crew.error.no-npm", defaultValue: "npm wasn't found next to Node.js."))
        }
        try FileManager.default.createDirectory(at: adapters, withIntermediateDirectories: true)
        let package = adapters.appendingPathComponent("package.json")
        if !FileManager.default.fileExists(atPath: package.path) {
            try Data(#"{"name":"bobi-crew-adapters","private":true}"#.utf8).write(to: package)
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: npm)
        p.arguments = ["install", "--prefix", adapters.path, "--omit=optional", "--no-audit", "--no-fund",
                       "--loglevel=error"] + packages
        p.environment = environment(node: node)
        p.currentDirectoryURL = adapters
        let errors = Pipe()
        p.standardError = errors
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        let status: Int32 = await withCheckedContinuation { c in
            DispatchQueue.global().async {
                let data = errors.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                if p.terminationStatus != 0 {
                    appendAppLog("bobi.log", "[Crew] npm install failed: \(escapedForLog(String(decoding: data.suffix(600), as: UTF8.self)))")
                }
                c.resume(returning: p.terminationStatus)
            }
        }
        guard status == 0 else {
            throw ACPError(code: -1, message: String(localized: "crew.error.install",
                defaultValue: "The connector couldn't be installed. Check the network and try again."))
        }
    }
}

// MARK: - Every Crew

@MainActor
final class CrewStore: ObservableObject {
    static let shared = CrewStore()

    /// Every Crew, newest first (the live state of the open ones).
    @Published private(set) var crews: [Crew] = []
    private var runtimes: [UUID: CrewRuntime] = [:]
    private var bridge: CrewBridge?
    private var installingMemory = false
    private var saving: [UUID: DispatchWorkItem] = [:]

    private static var folder: URL { CrewAgentLauncher.support.appendingPathComponent("Crews", isDirectory: true) }
    /// Where a new Crew works unless the user picks another folder.
    static var defaultWorkspace: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Bobi Crew", isDirectory: true)
    }

    private init() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        crews = files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(Crew.self, from: Data(contentsOf: $0)) }
            .map { var c = $0; c.closeWhatNobodyRuns(); return c }
            .sorted { $0.created > $1.created }
    }

    var open: [Crew] { crews.filter { $0.ended == nil } }
    var ended: [Crew] { crews.filter { $0.ended != nil } }
    func crew(_ id: UUID) -> Crew? { crews.first { $0.id == id } }

    /// The live Crew (started on demand: its agents start with the first message).
    func runtime(_ id: UUID) -> CrewRuntime? {
        if let r = runtimes[id] { return r }
        guard let crew = crew(id), crew.ended == nil else { return nil }
        let r = CrewRuntime(crew: crew, launcher: CrewAgentLauncher())
        r.onChange = { [weak self] crew in self?.changed(crew) }
        runtimes[id] = r
        startBridge()
        if crew.usesMemory && !CrewAgentLauncher.memoryInstalled && !installingMemory {
            // A Crew from before the memory, or the server removed: installed quietly, used from
            // the next agent that starts.
            installingMemory = true
            Task { @MainActor in
                try? await CrewAgentLauncher.installAdapters([], memory: true)
                installingMemory = false
            }
        }
        return r
    }

    @discardableResult
    func create(name: String, folder: URL, members: [CrewMember], memory: Bool = true) -> Crew {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let crew = Crew(name: name, folder: folder.path, members: members, usesMemory: memory)
        crews.insert(crew, at: 0)
        save(crew, now: true)
        return crew
    }

    func end(_ id: UUID) {
        runtime(id)?.end()
        runtimes[id] = nil
        CrewWindows.shared.close(id)
    }

    func delete(_ id: UUID) {
        runtimes[id]?.end()
        runtimes[id] = nil
        CrewWindows.shared.close(id)
        crews.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent("\(id.uuidString).json"))
    }

    // MARK: Long-term memory

    /// How many facts the shared memory holds (entities and their observations).
    static func memoryStats() -> (entities: Int, facts: Int) {
        guard let text = try? String(contentsOf: CrewAgentLauncher.memoryFile, encoding: .utf8) else { return (0, 0) }
        var entities = 0, facts = 0
        for line in text.split(separator: "\n") {
            guard let v = JSONValue.decode(Data(line.utf8)), v["type"]?.string == "entity" else { continue }
            entities += 1
            facts += v["observations"]?.array.count ?? 0
        }
        return (entities, facts)
    }

    /// Forgets everything (a copy is kept next to it, dated).
    static func clearMemory() {
        let file = CrewAgentLauncher.memoryFile
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        try? FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent()
            .appendingPathComponent("memory-\(stamp).jsonl.bak"))
    }

    /// Questions waiting in every open Crew (the sidebar and the notch show it).
    var waitingCount: Int { open.reduce(0) { $0 + $1.waitingCount } }

    /// A name for a new Crew: "Crew 3".
    var suggestedName: String {
        String(format: String(localized: "crew.default-name %lld", defaultValue: "Crew %lld"), crews.count + 1)
    }

    // MARK: Saving

    private func changed(_ crew: Crew) {
        if let i = crews.firstIndex(where: { $0.id == crew.id }) { crews[i] = crew }
        save(crew, now: crew.ended != nil)
    }

    private func save(_ crew: Crew, now: Bool) {
        saving[crew.id]?.cancel()
        let folder = Self.folder
        // Written off the main thread: the closure must not belong to the main actor.
        let write = DispatchWorkItem(block: Self.writer(crew, to: folder))
        saving[crew.id] = write
        if now { DispatchQueue.global(qos: .utility).async(execute: write) }
        else { DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.6, execute: write) }
    }

    private nonisolated static func writer(_ crew: Crew, to folder: URL) -> @Sendable () -> Void {
        {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(crew) {
                try? data.write(to: folder.appendingPathComponent("\(crew.id.uuidString).json"), options: .atomic)
            }
            // The board, as a page in the work folder (members can read it like any file).
            let page = URL(fileURLWithPath: crew.folder, isDirectory: true).appendingPathComponent("CREW.md")
            if FileManager.default.fileExists(atPath: crew.folder), crew.ended == nil || FileManager.default.fileExists(atPath: page.path) {
                try? Data(crew.markdown().utf8).write(to: page, options: .atomic)
            }
        }
    }

    private func startBridge() {
        guard bridge == nil else { return }
        let b = CrewBridge(path: CrewAgentLauncher.socketPath) { call in
            await MainActor.run { CrewStore.shared.runtimes[call.crewID] }?.handle(call)
                ?? .error("This Crew isn't open in Bobi.")
        }
        do {
            try b.start()
            bridge = b
        } catch {
            appendAppLog("bobi.log", "[Crew] socket failed: \(error)")
        }
    }

    /// Bobi quits: every agent with it.
    func shutdown() {
        runtimes.values.forEach { $0.suspend() }
        bridge?.stop()
    }
}
