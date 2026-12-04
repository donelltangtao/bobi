import Foundation

// MARK: - Crew: what is kept
//
// A Crew is one window where a lead agent splits the user's goal into tasks and hands them
// to the other members. Everything here is plain data, saved as one JSON file per Crew in
// ~/Library/Application Support/Bobi/Crews/, so an ended Crew can be read again.
// Foundation only: scripts/test-crew.sh tests it.

/// The command-line agents a Crew can bring in (each through ACP).
enum CrewAgentKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case claude, codex, gemini
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex:  "Codex"
        case .gemini: "Gemini"
        }
    }

    /// Short name used in the conversation and by the lead (`crew_assign`).
    var shortName: String {
        switch self {
        case .claude: "Claude"
        case .codex:  "Codex"
        case .gemini: "Gemini"
        }
    }

    /// Bobi's colour for the agent (the same as its pill), as hex.
    var colorHex: String {
        switch self {
        case .claude: "#D97757"
        case .codex:  "#2DD4BF"
        case .gemini: "#8AB4F8"
        }
    }

    /// The command-line tool that has to be installed and signed in.
    var cli: SubscriptionCLI {
        switch self {
        case .claude: .claude
        case .codex:  .codex
        case .gemini: .gemini
        }
    }

    /// The npm adapter that speaks ACP for it, or nil when the tool speaks it natively.
    var adapterPackage: String? {
        switch self {
        case .claude: "@agentclientprotocol/claude-agent-acp@0.114.0"
        case .codex:  "@agentclientprotocol/codex-acp@2.13.0"
        case .gemini: nil
        }
    }

    /// The default "what I'm good at" line.
    var defaultRole: String {
        switch self {
        case .claude: String(localized: "crew.role.claude", defaultValue: "Writing and code")
        case .codex:  String(localized: "crew.role.codex", defaultValue: "Plans, code and reviews")
        case .gemini: String(localized: "crew.role.gemini", defaultValue: "Research and images")
        }
    }
}

struct CrewMember: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var kind: CrewAgentKind
    /// "Codex", or "Codex 2" for a second Codex in the same Crew.
    var name: String
    /// What it does in this Crew (its name tag), read by the lead.
    var role: String
    var isLead: Bool

    init(id: UUID = UUID(), kind: CrewAgentKind, name: String, role: String, isLead: Bool) {
        self.id = id
        self.kind = kind
        self.name = name
        self.role = role
        self.isLead = isLead
    }
}

/// A task the lead handed to a member.
struct CrewTask: Codable, Identifiable, Equatable, Sendable {
    enum Status: String, Codable, Sendable { case running, done, failed, stopped }
    /// "t1", "t2"… — short, so the lead can name them back.
    let id: String
    let memberID: UUID
    let text: String
    var status: Status
    var result: String
    let started: Date
    var ended: Date?

    var seconds: Int? { ended.map { Int($0.timeIntervalSince(started).rounded()) } }
}

/// One thing an agent did (read a file, searched, ran a command), shown folded.
struct CrewStep: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    /// read, edit, delete, move, search, execute, think, fetch, other (ACP tool kinds)
    var kind: String
    var status: String
}

/// A question an agent asks before it acts.
struct CrewPermissionCard: Codable, Equatable, Sendable {
    struct Choice: Codable, Equatable, Sendable {
        let id: String
        let name: String
        let kind: String
    }
    let title: String
    let kind: String
    let choices: [Choice]
    /// nil while it waits; then "allowed", "allowedForCrew", "denied" or "expired".
    var answer: String?
}

/// One line of a Crew's conversation.
struct CrewEntry: Codable, Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case user, agent, task, permission, notice }
    let id: UUID
    var kind: Kind
    /// Who speaks (nil for the user and for notices).
    var memberID: UUID?
    /// Who the user spoke to (nil: the lead).
    var toMemberID: UUID?
    var text: String
    var steps: [CrewStep]
    var taskID: String?
    var permission: CrewPermissionCard?
    let date: Date

    init(kind: Kind, memberID: UUID? = nil, toMemberID: UUID? = nil, text: String = "",
         steps: [CrewStep] = [], taskID: String? = nil, permission: CrewPermissionCard? = nil, date: Date = Date()) {
        self.id = UUID()
        self.kind = kind
        self.memberID = memberID
        self.toMemberID = toMemberID
        self.text = text
        self.steps = steps
        self.taskID = taskID
        self.permission = permission
        self.date = date
    }
}

/// A finding a member pinned to the Crew's board (crew_note), for the others to read.
struct CrewNote: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let memberID: UUID
    let text: String
    let date: Date

    init(memberID: UUID, text: String, date: Date = Date()) {
        self.id = UUID()
        self.memberID = memberID
        self.text = text
        self.date = date
    }
}

struct Crew: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    /// The folder every member works in.
    var folder: String
    var members: [CrewMember]
    var tasks: [CrewTask]
    /// The conversation: you, the lead, the task cards, the questions.
    var entries: [CrewEntry]
    /// Each member's own turns (its column in the side-by-side view), by member id.
    var memberLogs: [UUID: [CrewEntry]]
    /// How many tasks the lead may hand out for one message of yours.
    var taskLimit: Int
    /// "Allow for this Crew" was chosen once: later questions are answered on their own.
    var allowAll: Bool
    let created: Date
    var ended: Date?
    /// The board: what members pinned for the others.
    var notes: [CrewNote]
    /// Each member's ACP session, by member id: reopened with session/load after a restart.
    var sessions: [String: String]
    /// The long-term memory every Crew shares (the MCP memory server's knowledge graph).
    var usesMemory: Bool

    init(name: String, folder: String, members: [CrewMember], taskLimit: Int = 10, usesMemory: Bool = true) {
        self.id = UUID()
        self.name = name
        self.folder = folder
        self.members = members
        self.tasks = []
        self.entries = []
        self.memberLogs = [:]
        self.taskLimit = taskLimit
        self.allowAll = false
        self.created = Date()
        self.notes = []
        self.sessions = [:]
        self.usesMemory = usesMemory
    }

    // Crews saved before notes, sessions and memory read the same.
    private enum CodingKeys: String, CodingKey {
        case id, name, folder, members, tasks, entries, memberLogs, taskLimit, allowAll, created, ended
        case notes, sessions, usesMemory
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        folder = try c.decode(String.self, forKey: .folder)
        members = try c.decode([CrewMember].self, forKey: .members)
        tasks = try c.decode([CrewTask].self, forKey: .tasks)
        entries = try c.decode([CrewEntry].self, forKey: .entries)
        memberLogs = try c.decodeIfPresent([UUID: [CrewEntry]].self, forKey: .memberLogs) ?? [:]
        taskLimit = try c.decodeIfPresent(Int.self, forKey: .taskLimit) ?? 10
        allowAll = try c.decodeIfPresent(Bool.self, forKey: .allowAll) ?? false
        created = try c.decode(Date.self, forKey: .created)
        ended = try c.decodeIfPresent(Date.self, forKey: .ended)
        notes = try c.decodeIfPresent([CrewNote].self, forKey: .notes) ?? []
        sessions = try c.decodeIfPresent([String: String].self, forKey: .sessions) ?? [:]
        usesMemory = try c.decodeIfPresent(Bool.self, forKey: .usesMemory) ?? true
    }

    /// The board, as crew_board answers it: the tasks and what came of them, then the notes.
    func boardText(maxResult: Int = 1200) -> String {
        var lines: [String] = []
        if tasks.isEmpty && notes.isEmpty { return "The board is empty: no task, no note yet." }
        if !tasks.isEmpty {
            lines.append("TASKS")
            for t in tasks {
                let who = member(t.memberID)?.name ?? "?"
                var line = "[\(t.id) · \(who) · \(t.status.rawValue)] \(t.text)"
                if !t.result.isEmpty { line += "\n  → " + String(t.result.prefix(maxResult)).replacingOccurrences(of: "\n", with: "\n    ") }
                lines.append(line)
            }
        }
        if !notes.isEmpty {
            lines.append("NOTES")
            for n in notes { lines.append("- \(member(n.memberID)?.name ?? "?"): \(n.text)") }
        }
        return lines.joined(separator: "\n")
    }

    /// What a lead starting afresh needs to carry on: the last exchanges and the board.
    func recap(maxEntries: Int = 12) -> String? {
        let said = entries.filter { ($0.kind == .user || $0.kind == .agent) && !$0.text.isEmpty }.suffix(maxEntries)
        guard !said.isEmpty || !tasks.isEmpty else { return nil }
        var lines = ["此前在这个 Crew 里的对话（最近 \(said.count) 条）："]
        for e in said {
            let who = e.kind == .user ? "用户" + (member(e.toMemberID).map { "→\($0.name)" } ?? "") : (member(e.memberID)?.name ?? "?")
            lines.append("\(who)：\(String(e.text.prefix(400)))")
        }
        lines.append("")
        lines.append("任务板：")
        lines.append(boardText(maxResult: 300))
        return lines.joined(separator: "\n")
    }

    /// CREW.md, written in the work folder: the Crew as a page anyone can read.
    func markdown() -> String {
        var out = ["# \(name)", ""]
        if let goal = entries.first(where: { $0.kind == .user })?.text { out += ["**目标**：\(goal)", ""] }
        out.append("## 成员")
        for m in members { out.append("- \(m.name)\(m.isLead ? "（领队）" : "")：\(m.role)") }
        out += ["", "## 任务"]
        if tasks.isEmpty { out.append("（还没有）") }
        for t in tasks {
            out.append("### \(t.id) · \(member(t.memberID)?.name ?? "?") · \(t.status.rawValue)")
            out.append(t.text)
            if !t.result.isEmpty { out += ["", "> " + t.result.replacingOccurrences(of: "\n", with: "\n> ")] }
            out.append("")
        }
        if !notes.isEmpty {
            out += ["## 笔记"]
            for n in notes { out.append("- \(member(n.memberID)?.name ?? "?")：\(n.text)") }
        }
        out += ["", "_由啵比 Crew 自动维护。_"]
        return out.joined(separator: "\n")
    }

    var lead: CrewMember? { members.first(where: \.isLead) }
    func member(_ id: UUID?) -> CrewMember? { members.first { $0.id == id } }

    /// The member the lead (or an @mention) means: by name, case and spaces ignored,
    /// "codex2" for "Codex 2"; a lone kind name ("gemini") when only one member has it.
    func member(named raw: String) -> CrewMember? {
        let key = Self.key(raw)
        if let exact = members.first(where: { Self.key($0.name) == key }) { return exact }
        let ofKind = members.filter { Self.key($0.kind.shortName) == key || $0.kind.rawValue == key }
        return ofKind.count == 1 ? ofKind[0] : nil
    }

    private static func key(_ s: String) -> String {
        s.lowercased().filter { !$0.isWhitespace && $0 != "@" }
    }

    /// The name for one more member of `kind`: "Gemini", then "Gemini 2", "Gemini 3"…
    func nextName(for kind: CrewAgentKind) -> String {
        let taken = Set(members.map(\.name))
        if !taken.contains(kind.shortName) { return kind.shortName }
        var n = 2
        while taken.contains("\(kind.shortName) \(n)") { n += 1 }
        return "\(kind.shortName) \(n)"
    }

    var nextTaskID: String { "t\(tasks.count + 1)" }

    /// Questions still waiting for a click.
    var waitingCount: Int {
        entries.filter { $0.kind == .permission && $0.permission?.answer == nil }.count
    }

    /// Read from disk with no agent running: its unanswered questions can't be answered any
    /// more, and its running tasks have stopped.
    mutating func closeWhatNobodyRuns() {
        for i in entries.indices where entries[i].kind == .permission && entries[i].permission?.answer == nil {
            entries[i].permission?.answer = "expired"
        }
        for i in tasks.indices where tasks[i].status == .running {
            tasks[i].status = .stopped
        }
    }

    /// The `@name` a message starts with, and the message without it.
    func addressee(of text: String) -> (CrewMember?, String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("@") else { return (nil, trimmed) }
        // Longest name first, so "@Codex 2 …" isn't read as "@Codex".
        for m in members.sorted(by: { $0.name.count > $1.name.count }) {
            let tag = "@" + m.name
            if trimmed.lowercased().hasPrefix(tag.lowercased()) {
                let rest = trimmed.dropFirst(tag.count).trimmingCharacters(in: .whitespacesAndNewlines)
                return (m.isLead ? nil : m, rest)
            }
        }
        return (nil, trimmed)
    }
}

// MARK: - What the agents are told

enum CrewPrompts {
    static let memoryRules = """
    长期记忆（名为 memory 的 MCP 服务，所有 Crew 共用的知识图谱）：开始前用 search_nodes 查和目标有关的事实（用户偏好、项目背景、以前的决定）；做完后把值得以后记住的事实用 create_entities / add_observations 记下来，一条观察只写一个事实。不要记密码、密钥、验证码这类机密。
    """

    /// Put before the first message to the lead.
    static func leadBriefing(crew: Crew) -> String {
        let others = crew.members.filter { !$0.isLead }
        let list = others.isEmpty ? "（暂无成员）" : others.map { "- \($0.name)：\($0.role)" }.joined(separator: "\n")
        var text = """
        你是 Bobi Crew「\(crew.name)」的领队。用户告诉你目标，你负责拆任务、派给成员、最后汇总。
        成员：
        \(list)
        工具（来自名为 crew 的 MCP 服务）：
        - crew_assign(member, task)：把一项任务派给一个成员，立刻返回任务编号；可以连着派几项，让成员并行做。
        - crew_wait(task_ids)：等这些任务做完，拿回结果（不填就等全部）。
        - crew_members()：看成员和他们的状态。
        - crew_board()：看任务板（所有任务、结果和成员记下的笔记）。crew_note(text)：往任务板上记一条笔记。
        规则：成员看不到你和用户的对话，派活时把背景、要交付什么写清楚；需要用到别人的成果时，让成员先看 crew_board。简单的问题自己回答，不用派活。每条用户消息最多派 \(crew.taskLimit) 项任务。所有人共用工作文件夹 \(crew.folder)，里面的 CREW.md 是任务板的副本。用用户的语言回答。
        """
        if crew.usesMemory { text += "\n" + memoryRules }
        return text
    }

    /// What a member gets for a task.
    static func task(_ task: CrewTask, member: CrewMember, crew: Crew) -> String {
        let lead = crew.lead?.name ?? "领队"
        var text = """
        你是 Bobi Crew「\(crew.name)」的成员 \(member.name)，你的分工：\(member.role)。
        领队 \(lead) 派给你一项任务（编号 \(task.id)）：
        \(task.text)

        工作文件夹：\(crew.folder)。其他成员的成果在任务板上：用 crew_board() 查看；你发现了别人也该知道的事，用 crew_note(text) 记下来。做完后用简洁的话汇报结果；需要交付的文件放进工作文件夹并写明路径。用任务的语言回答。
        """
        if crew.usesMemory { text += "\n" + memoryRules }
        return text
    }
}
