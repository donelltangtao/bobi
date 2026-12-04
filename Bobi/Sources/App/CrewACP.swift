import Foundation

// MARK: - Crew: talking to an agent over ACP
//
// A Crew's members are the user's own command-line agents (Claude Code, Codex, Gemini CLI…),
// each run through the Agent Client Protocol (agentclientprotocol.com): JSON-RPC 2.0, one
// message per line, on the agent's stdin and stdout. Claude Code and Codex speak it through
// their official adapters (@agentclientprotocol/claude-agent-acp, …/codex-acp), Gemini CLI
// natively (`gemini --acp`).
//
// Only what a Crew needs is here: initialize, session/new, session/prompt, session/cancel,
// the session/update notifications and the session/request_permission request. Messages are
// read as loose JSON (agents add their own `_meta` and extension methods), so a field we
// don't know is skipped instead of failing the whole message.
//
// Foundation only: scripts/test-crew.sh runs it against a stand-in agent.

/// A JSON value that can cross actors.
enum JSONValue: Sendable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(_ any: Any?) {
        switch any {
        case nil, is NSNull: self = .null
        case let n as NSNumber:
            // JSONSerialization gives NSNumber for numbers and booleans alike (and `as Bool`
            // would take 0 and 1): a boolean is the CFBoolean singleton.
            if CFGetTypeID(n) == CFBooleanGetTypeID() { self = .bool(n.boolValue) } else { self = .number(n.doubleValue) }
        case let s as String: self = .string(s)
        case let a as [Any]: self = .array(a.map { JSONValue($0) })
        case let o as [String: Any]: self = .object(o.mapValues { JSONValue($0) })
        default: self = .null
        }
    }

    var any: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .number(let n): return n.rounded() == n && abs(n) < 1e15 ? Int(n) as Any : n
        case .string(let s): return s
        case .array(let a): return a.map(\.any)
        case .object(let o): return o.mapValues(\.any)
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    var string: String? { if case .string(let s) = self { return s }; return nil }
    var array: [JSONValue] { if case .array(let a) = self { return a }; return [] }
    var int: Int? { if case .number(let n) = self { return Int(n) }; return nil }

    /// One line of JSON.
    func encoded() -> Data {
        (try? JSONSerialization.data(withJSONObject: any, options: [.withoutEscapingSlashes])) ?? Data("null".utf8)
    }

    static func decode(_ data: Data) -> JSONValue? {
        guard let any = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        return JSONValue(any)
    }
}

struct ACPError: Error, Sendable, Equatable, CustomStringConvertible {
    let code: Int
    let message: String
    var description: String { message }

    static let notRunning = ACPError(code: -1, message: "The agent isn't running.")
    static let exited = ACPError(code: -2, message: "The agent stopped.")
    static let methodNotFound = ACPError(code: -32601, message: "Method not found")
}

/// One agent process and the JSON-RPC conversation with it.
final class ACPConnection: @unchecked Sendable {
    /// `session/update` and other notifications from the agent (nil: dropped, e.g. the history
    /// an agent replays while a session is loaded).
    var onNotification: (@Sendable (_ method: String, _ params: JSONValue) -> Void)? {
        get { lock.withLock { notificationHandler } }
        set { lock.withLock { notificationHandler = newValue } }
    }
    private var notificationHandler: (@Sendable (_ method: String, _ params: JSONValue) -> Void)?
    /// Requests from the agent (permission, …): answer with a result or an error.
    var onRequest: (@Sendable (_ method: String, _ params: JSONValue) async -> Result<JSONValue, ACPError>)?
    /// The process ended (on its own or stopped).
    var onExit: (@Sendable (_ status: Int32) -> Void)?

    private let process = Process()
    private let input = Pipe(), output = Pipe(), errors = Pipe()
    private let lock = NSLock()
    private var nextID = 0
    private var pending: [Int: CheckedContinuation<JSONValue, Error>] = [:]
    private var buffer = Data()
    private var stderrTail = Data()
    private var ended = false

    init(executable: URL, arguments: [String], environment: [String: String], directory: URL) {
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = directory
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
    }

    var isRunning: Bool { process.isRunning }

    /// The last lines the agent wrote on stderr (shown when it fails to start).
    var recentErrors: String {
        lock.withLock { String(decoding: stderrTail, as: UTF8.self) }
    }

    func start() throws {
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else { return }
            if data.isEmpty { handle.readabilityHandler = nil; return }
            self.received(data)
        }
        errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else { return }
            if data.isEmpty { handle.readabilityHandler = nil; return }
            self.lock.withLock {
                self.stderrTail.append(data)
                if self.stderrTail.count > 4096 { self.stderrTail = self.stderrTail.suffix(4096) }
            }
        }
        process.terminationHandler = { [weak self] p in
            self?.finish(status: p.terminationStatus)
        }
        try process.run()
    }

    /// Asks the agent to quit, then kills it a second later.
    func stop() {
        guard process.isRunning else { return }
        try? input.fileHandleForWriting.close()
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [process] in
            if process.isRunning { kill(pid, SIGKILL) }
        }
    }

    // MARK: Sending

    func call(_ method: String, _ params: JSONValue) async throws -> JSONValue {
        try await withCheckedThrowingContinuation { continuation in
            let id: Int? = lock.withLock {
                if ended { return nil }
                let id = nextID
                nextID += 1
                pending[id] = continuation
                return id
            }
            guard let id else { continuation.resume(throwing: ACPError.exited); return }
            write(.object(["jsonrpc": .string("2.0"), "id": .number(Double(id)), "method": .string(method), "params": params]))
        }
    }

    func notify(_ method: String, _ params: JSONValue) {
        write(.object(["jsonrpc": .string("2.0"), "method": .string(method), "params": params]))
    }

    private func write(_ message: JSONValue) {
        var data = message.encoded()
        data.append(0x0A)
        lock.withLock {
            guard !ended else { return }
            try? input.fileHandleForWriting.write(contentsOf: data)
        }
    }

    // MARK: Receiving

    private func received(_ data: Data) {
        var lines: [Data] = []
        lock.withLock {
            buffer.append(data)
            while let nl = buffer.firstIndex(of: 0x0A) {
                lines.append(buffer[buffer.startIndex..<nl])
                buffer.removeSubrange(buffer.startIndex...nl)
            }
        }
        for line in lines where !line.isEmpty {
            guard let message = JSONValue.decode(Data(line)) else { continue }
            handle(message)
        }
    }

    private func handle(_ message: JSONValue) {
        let method = message["method"]?.string
        let id = message["id"]
        if let method {
            let params = message["params"] ?? .null
            if let id, id != .null {
                // A request from the agent: answer it, even when nobody handles it.
                let handler = onRequest
                Task {
                    let result = await handler?(method, params) ?? .failure(.methodNotFound)
                    var reply: [String: JSONValue] = ["jsonrpc": .string("2.0"), "id": id]
                    switch result {
                    case .success(let value): reply["result"] = value
                    case .failure(let error):
                        reply["error"] = .object(["code": .number(Double(error.code)), "message": .string(error.message)])
                    }
                    self.write(.object(reply))
                }
            } else {
                onNotification?(method, params)
            }
            return
        }
        // A response to one of ours.
        guard let n = id?.int else { return }
        let continuation = lock.withLock { pending.removeValue(forKey: n) }
        if let error = message["error"] {
            continuation?.resume(throwing: ACPError(code: error["code"]?.int ?? -32603,
                                                    message: error["message"]?.string ?? "Agent error"))
        } else {
            continuation?.resume(returning: message["result"] ?? .null)
        }
    }

    private func finish(status: Int32) {
        let waiting: [CheckedContinuation<JSONValue, Error>] = lock.withLock {
            ended = true
            let all = Array(pending.values)
            pending.removeAll()
            return all
        }
        waiting.forEach { $0.resume(throwing: ACPError.exited) }
        onExit?(status)
    }
}

// MARK: - What an agent says while it works

/// A `session/update`, read into what a Crew shows.
enum ACPUpdate: Sendable, Equatable {
    case message(String)
    case thought(String)
    case toolCall(id: String, title: String, kind: String, status: String)
    case toolCallUpdate(id: String, title: String?, status: String?, output: String?)
    case plan([String])
    case other(String)

    init(_ update: JSONValue) {
        let kind = update["sessionUpdate"]?.string ?? ""
        switch kind {
        case "agent_message_chunk":
            self = .message(Self.text(update["content"]))
        case "agent_thought_chunk":
            self = .thought(Self.text(update["content"]))
        case "tool_call":
            self = .toolCall(id: update["toolCallId"]?.string ?? UUID().uuidString,
                             title: update["title"]?.string ?? "",
                             kind: update["kind"]?.string ?? "other",
                             status: update["status"]?.string ?? "pending")
        case "tool_call_update":
            let output = update["content"]?.array.compactMap { item -> String? in
                let t = Self.text(item["content"])
                return t.isEmpty ? nil : t
            }.joined(separator: "\n")
            self = .toolCallUpdate(id: update["toolCallId"]?.string ?? "",
                                   title: update["title"]?.string,
                                   status: update["status"]?.string,
                                   output: (output?.isEmpty ?? true) ? nil : output)
        case "plan":
            self = .plan(update["entries"]?.array.compactMap { $0["content"]?.string } ?? [])
        default:
            self = .other(kind)
        }
    }

    /// The text of a content block (`{"type":"text","text":…}`), or "".
    static func text(_ block: JSONValue?) -> String {
        guard let block else { return "" }
        if block["type"]?.string == "text" { return block["text"]?.string ?? "" }
        return ""
    }
}

/// A `session/request_permission`: what the agent wants to do and the answers it offers.
struct ACPPermission: Sendable, Equatable {
    struct Option: Sendable, Equatable {
        let id: String
        let name: String
        /// allow_once, allow_always, reject_once, reject_always
        let kind: String
        var allows: Bool { kind.hasPrefix("allow") }
    }
    let sessionID: String
    let toolCallID: String
    let title: String
    let kind: String
    let options: [Option]

    init(_ params: JSONValue) {
        sessionID = params["sessionId"]?.string ?? ""
        let call = params["toolCall"]
        toolCallID = call?["toolCallId"]?.string ?? ""
        title = call?["title"]?.string ?? ""
        kind = call?["kind"]?.string ?? "other"
        options = params["options"]?.array.compactMap { o in
            guard let id = o["optionId"]?.string else { return nil }
            return Option(id: id, name: o["name"]?.string ?? id, kind: o["kind"]?.string ?? "")
        } ?? []
    }

    /// The option of that kind, or the nearest one.
    func option(_ kind: String) -> Option? {
        if let exact = options.first(where: { $0.kind == kind }) { return exact }
        let allow = kind.hasPrefix("allow")
        return options.first { $0.allows == allow }
    }

    static func answer(_ option: Option?) -> JSONValue {
        guard let option else { return .object(["outcome": .object(["outcome": .string("cancelled")])]) }
        return .object(["outcome": .object(["outcome": .string("selected"), "optionId": .string(option.id)])])
    }
}

// MARK: - A session with one agent

/// An agent, started and initialized, with its one session.
final class ACPAgent: @unchecked Sendable {
    let connection: ACPConnection
    private(set) var sessionID = ""
    private(set) var agentName = ""

    init(connection: ACPConnection) {
        self.connection = connection
    }

    /// Whether the session was loaded back (session/load) rather than opened new.
    private(set) var resumed = false

    /// Starts the process, initializes, then loads `resume` (when the agent can) or opens a new
    /// session in `directory` with `mcpServers`. `meta` goes to the agent as `_meta`.
    func open(directory: String, mcpServers: [JSONValue], resume: String? = nil, meta: JSONValue? = nil) async throws {
        try connection.start()
        let initResult = try await connection.call("initialize", .object([
            "protocolVersion": .number(1),
            "clientCapabilities": .object([
                // The Crew reads and writes no file for the agent and lends it no terminal:
                // each agent uses its own tools, asking for permission as it does in a terminal.
                "fs": .object(["readTextFile": .bool(false), "writeTextFile": .bool(false)]),
                "terminal": .bool(false),
            ]),
            "clientInfo": .object(["name": .string("bobi"), "title": .string("Bobi Crew"), "version": .string("1")]),
        ]))
        agentName = initResult["agentInfo"]?["title"]?.string ?? initResult["agentInfo"]?["name"]?.string ?? ""
        var params: [String: JSONValue] = ["cwd": .string(directory), "mcpServers": .array(mcpServers)]
        if let meta { params["_meta"] = meta }
        if let resume, initResult["agentCapabilities"]?["loadSession"] == .bool(true) {
            params["sessionId"] = .string(resume)
            // The agent replays the history as session/update: nobody listens yet, so it's dropped.
            if (try? await connection.call("session/load", .object(params))) != nil {
                sessionID = resume
                resumed = true
                return
            }
            params["sessionId"] = nil
        }
        let session = try await connection.call("session/new", .object(params))
        guard let id = session["sessionId"]?.string else {
            throw ACPError(code: -32603, message: "The agent opened no session.")
        }
        sessionID = id
    }

    /// Sends one prompt and waits for the turn to end. Returns the stop reason.
    func prompt(_ text: String) async throws -> String {
        let result = try await connection.call("session/prompt", .object([
            "sessionId": .string(sessionID),
            "prompt": .array([.object(["type": .string("text"), "text": .string(text)])]),
        ]))
        return result["stopReason"]?.string ?? "end_turn"
    }

    /// Stops the turn in progress (the pending prompt ends with "cancelled").
    func cancel() {
        connection.notify("session/cancel", .object(["sessionId": .string(sessionID)]))
    }

    func close() { connection.stop() }

    /// A stdio MCP server entry for session/new.
    static func stdioServer(name: String, command: String, args: [String], env: [String: String]) -> JSONValue {
        .object([
            "name": .string(name),
            "command": .string(command),
            "args": .array(args.map { .string($0) }),
            "env": .array(env.sorted { $0.key < $1.key }.map {
                .object(["name": .string($0.key), "value": .string($0.value)])
            }),
        ])
    }
}
