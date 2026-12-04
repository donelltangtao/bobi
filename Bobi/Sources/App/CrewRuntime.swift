import Foundation

// MARK: - Crew: one Crew at work
//
// The lead gets the user's messages; through its crew tools (CrewBridge) it hands tasks to the
// other members, who work in parallel in the same folder; their answers go back to the lead,
// who sums up. Every agent asks before it acts (session/request_permission): the question shows
// as a card in the conversation and waits for a click, unless "Allow for this Crew" was chosen.
//
// No AppKit: how an agent is started comes from a CrewLauncher, so scripts/test-crew.sh runs a
// whole Crew on stand-in agents.

/// How a Crew starts its agents.
protocol CrewLauncher: Sendable {
    /// The agent's process, not started yet.
    func connection(for member: CrewMember, crew: Crew) throws -> ACPConnection
    /// The MCP servers a member gets: the board (and, for the lead, the tools to hand out work),
    /// and the long-term memory when the Crew uses it.
    func servers(for member: CrewMember, crew: Crew, token: String) -> [JSONValue]
    /// `_meta` for session/new (Claude: our own tools need no permission).
    func sessionMeta(for member: CrewMember) -> JSONValue?
}

extension CrewLauncher {
    func sessionMeta(for member: CrewMember) -> JSONValue? { nil }
}

enum CrewMemberStatus: Equatable, Sendable {
    case idle, starting, working, waiting
    case failed(String)
}

@MainActor
final class CrewRuntime: ObservableObject {
    @Published private(set) var crew: Crew
    @Published private(set) var status: [UUID: CrewMemberStatus] = [:]
    /// Called after every change worth saving.
    var onChange: ((Crew) -> Void)?

    let token = UUID().uuidString
    private let launcher: CrewLauncher
    private var agents: [UUID: ACPAgent] = [:]
    private var opening: [UUID: Task<ACPAgent, Error>] = [:]
    /// Each member's turns run one after the other.
    private var queue: [UUID: Task<Void, Never>] = [:]
    /// Where a member's words go right now: an entry of the conversation, or of its own log.
    private enum Target { case main(UUID), log(UUID) }
    private var target: [UUID: Target] = [:]
    private var briefed = false
    private var tasksThisTurn = 0
    private var permissionWaiters: [UUID: CheckedContinuation<String?, Never>] = [:]

    /// How long crew_wait holds before it answers "still working" (agents give MCP tools about a
    /// minute; the lead just calls crew_wait again).
    var waitSlice: Duration = .seconds(45)

    init(crew: Crew, launcher: CrewLauncher) {
        self.crew = crew
        self.launcher = launcher
        for m in crew.members { status[m.id] = .idle }
        self.crew.closeWhatNobodyRuns()
    }

    var isEnded: Bool { crew.ended != nil }
    func isBusy(_ id: UUID) -> Bool {
        switch status[id] ?? .idle { case .starting, .working, .waiting: true; default: false }
    }
    var anyBusy: Bool { crew.members.contains { isBusy($0.id) } }

    // MARK: You speak

    /// A message from the user: to the lead, or to the member it starts with (`@Gemini …`).
    func send(_ raw: String) {
        guard !isEnded else { return }
        let (addressee, text) = crew.addressee(of: raw)
        guard !text.isEmpty, let lead = crew.lead else { return }
        let to = addressee ?? lead
        let history = crew.recap()
        append(CrewEntry(kind: .user, toMemberID: addressee?.id, text: text))
        if to.isLead { tasksThisTurn = 0 }
        enqueue(to.id) { [weak self] in
            guard let self else { return }
            let entry = CrewEntry(kind: .agent, memberID: to.id)
            self.append(entry)
            self.target[to.id] = .main(entry.id)
            var prompt = text
            if to.isLead {
                // Opened first, to know whether it remembers (a session loaded back) or starts afresh.
                _ = try? await self.agent(for: to.id)
                prompt = self.leadPrompt(text, history: history)
            }
            _ = await self.run(to.id, prompt)
        }
    }

    /// The lead's message: the briefing first when it hasn't had it (a new session, the team
    /// changed), and what was said before when it starts afresh in a Crew with a history.
    private func leadPrompt(_ text: String, history: String?) -> String {
        guard !briefed else { return text }
        briefed = true
        var prompt = CrewPrompts.leadBriefing(crew: crew)
        if let lead = crew.lead, agents[lead.id]?.resumed != true, let history {
            prompt += "\n\n" + history
        }
        return prompt + "\n\n用户：" + text
    }

    // MARK: The lead's tools

    func handle(_ call: CrewToolCall) async -> CrewToolAnswer {
        guard call.token == token else { return .error("Wrong Crew token.") }
        guard !isEnded else { return .error("This Crew has ended.") }
        switch call.tool {
        case "crew_members":
            return CrewToolAnswer(text: membersText(), isError: false)
        case "crew_assign":
            guard let name = call.args["member"]?.string, let text = call.args["task"]?.string,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .error("crew_assign needs member and task.")
            }
            return assign(to: name, text)
        case "crew_wait":
            let ids = call.args["task_ids"]?.array.compactMap(\.string) ?? []
            return await wait(for: ids)
        case "crew_board":
            return CrewToolAnswer(text: crew.boardText(), isError: false)
        case "crew_note":
            guard let text = call.args["text"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                return .error("crew_note needs text.")
            }
            guard let who = crew.member(call.memberID) ?? crew.lead else { return .error("Unknown member.") }
            crew.notes.append(CrewNote(memberID: who.id, text: String(text.prefix(2000))))
            changed()
            return CrewToolAnswer(text: "Pinned to the board.", isError: false)
        default:
            return .error("Unknown tool \(call.tool).")
        }
    }

    private func membersText() -> String {
        crew.members.map { m in
            let state: String
            switch status[m.id] ?? .idle {
            case .idle: state = "idle"
            case .starting, .working: state = "busy"
            case .waiting: state = "waiting for the user"
            case .failed(let why): state = "unavailable (\(why))"
            }
            return "\(m.name)\(m.isLead ? " (lead, you)" : "") — \(m.role) — \(state)"
        }.joined(separator: "\n")
    }

    func assign(to name: String, _ text: String) -> CrewToolAnswer {
        guard let member = crew.member(named: name), !member.isLead else {
            let names = crew.members.filter { !$0.isLead }.map(\.name).joined(separator: ", ")
            return .error("No member named \(name). Members: \(names.isEmpty ? "none" : names).")
        }
        if case .failed(let why) = status[member.id] ?? .idle {
            return .error("\(member.name) is unavailable: \(why)")
        }
        guard tasksThisTurn < crew.taskLimit else {
            return .error("The limit of \(crew.taskLimit) tasks for this message is reached. Sum up with what you have.")
        }
        tasksThisTurn += 1
        let task = CrewTask(id: crew.nextTaskID, memberID: member.id, text: text, status: .running,
                            result: "", started: Date())
        crew.tasks.append(task)
        // The lead's next words start below the card.
        if let lead = crew.lead { target[lead.id] = nil }
        append(CrewEntry(kind: .task, memberID: member.id, taskID: task.id))
        let prompt = CrewPrompts.task(task, member: member, crew: crew)
        enqueue(member.id) { [weak self] in
            guard let self else { return }
            guard self.taskStatus(task.id) == .running else { return }
            let entry = CrewEntry(kind: .agent, memberID: member.id, taskID: task.id)
            self.crew.memberLogs[member.id, default: []].append(
                CrewEntry(kind: .user, memberID: self.crew.lead?.id, text: task.text, taskID: task.id))
            self.crew.memberLogs[member.id, default: []].append(entry)
            self.target[member.id] = .log(entry.id)
            let outcome = await self.run(member.id, prompt)
            let said = self.crew.memberLogs[member.id]?.first { $0.id == entry.id }?.text ?? ""
            self.finishTask(task.id, outcome: outcome, said: said)
        }
        return CrewToolAnswer(text: "Assigned \(task.id) to \(member.name).", isError: false)
    }

    private func taskStatus(_ id: String) -> CrewTask.Status? { crew.tasks.first { $0.id == id }?.status }

    private func finishTask(_ id: String, outcome: Result<String, Error>, said: String) {
        guard let i = crew.tasks.firstIndex(where: { $0.id == id }), crew.tasks[i].status == .running else { return }
        crew.tasks[i].ended = Date()
        switch outcome {
        case .success(let stop) where stop == "cancelled":
            crew.tasks[i].status = .stopped
            crew.tasks[i].result = said
        case .success:
            crew.tasks[i].status = .done
            crew.tasks[i].result = said.trimmingCharacters(in: .whitespacesAndNewlines)
        case .failure(let error):
            crew.tasks[i].status = .failed
            crew.tasks[i].result = "\(error)"
        }
        changed()
    }

    func wait(for requested: [String]) async -> CrewToolAnswer {
        let ids = requested.isEmpty ? crew.tasks.filter { $0.status == .running }.map(\.id) : requested
        let unknown = ids.filter { id in !crew.tasks.contains { $0.id == id } }
        guard unknown.isEmpty else { return .error("Unknown task ids: \(unknown.joined(separator: ", ")).") }
        guard !ids.isEmpty else { return CrewToolAnswer(text: "No task is running.", isError: false) }

        // Wait for all of them, or for the slice to pass.
        let deadline = ContinuousClock.now + waitSlice
        while ids.contains(where: { taskStatus($0) == .running }), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(250))
        }

        var lines: [String] = []
        var running: [String] = []
        for id in ids {
            guard let t = crew.tasks.first(where: { $0.id == id }) else { continue }
            let who = crew.member(t.memberID)?.name ?? "?"
            switch t.status {
            case .running: running.append(id)
            case .done: lines.append("[\(id) · \(who) · done]\n\(t.result.isEmpty ? "(no text)" : t.result)")
            case .failed: lines.append("[\(id) · \(who) · failed]\n\(t.result)")
            case .stopped: lines.append("[\(id) · \(who) · stopped by the user]")
            }
        }
        if !running.isEmpty {
            lines.append("Still working: \(running.joined(separator: ", ")). Call crew_wait again for them.")
        }
        return CrewToolAnswer(text: lines.joined(separator: "\n\n"), isError: false)
    }

    // MARK: Questions

    enum Answer { case allow, allowForCrew, deny }

    func answer(_ entryID: UUID, _ answer: Answer) {
        guard let i = crew.entries.firstIndex(where: { $0.id == entryID }),
              let card = crew.entries[i].permission, card.answer == nil else { return }
        let kind: String
        switch answer {
        case .allow: kind = "allow_once"; crew.entries[i].permission?.answer = "allowed"
        case .allowForCrew:
            kind = "allow_always"
            crew.entries[i].permission?.answer = "allowedForCrew"
            crew.allowAll = true
        case .deny: kind = "reject_once"; crew.entries[i].permission?.answer = "denied"
        }
        let chosen = card.choices.first { $0.kind == kind }
            ?? card.choices.first { $0.kind.hasPrefix(kind.hasPrefix("allow") ? "allow" : "reject") }
        changed()
        permissionWaiters.removeValue(forKey: entryID)?.resume(returning: chosen?.id)
        if answer == .allowForCrew {
            // The other cards still up are answered the same way.
            for other in crew.entries where other.kind == .permission && other.permission?.answer == nil {
                self.answer(other.id, .allow)
            }
        }
    }

    private func ask(_ request: ACPPermission, from memberID: UUID) async -> JSONValue {
        if crew.allowAll {
            return ACPPermission.answer(request.option("allow_always") ?? request.option("allow_once"))
        }
        let card = CrewPermissionCard(
            title: request.title, kind: request.kind,
            choices: request.options.map { .init(id: $0.id, name: $0.name, kind: $0.kind) })
        let entry = CrewEntry(kind: .permission, memberID: memberID, permission: card)
        append(entry)
        let before = status[memberID]
        status[memberID] = .waiting
        if let lead = crew.lead, memberID == lead.id { target[lead.id] = nil }
        let optionID = await withCheckedContinuation { c in permissionWaiters[entry.id] = c }
        if status[memberID] == .waiting { status[memberID] = before ?? .working }
        guard let optionID, let option = request.options.first(where: { $0.id == optionID }) else {
            return ACPPermission.answer(nil)
        }
        return ACPPermission.answer(option)
    }

    // MARK: Stopping

    func stop(_ memberID: UUID) {
        agents[memberID]?.cancel()
        for t in crew.tasks where t.memberID == memberID && t.status == .running {
            finishTask(t.id, outcome: .success("cancelled"), said: "")
        }
        expireQuestions(of: memberID)
    }

    func stopAll() {
        crew.members.forEach { stop($0.id) }
    }

    /// Ends the Crew: every agent quits; the conversation stays, read-only.
    func end() {
        stopAll()
        agents.values.forEach { $0.close() }
        agents.removeAll()
        opening.values.forEach { $0.cancel() }
        opening.removeAll()
        crew.ended = Date()
        for m in crew.members { status[m.id] = .idle }
        changed()
    }

    /// Bobi quits: the agents quit, the Crew stays open (they start again with the next message).
    func suspend() {
        stopAll()
        agents.values.forEach { $0.close() }
        agents.removeAll()
        briefed = false
    }

    private func expireQuestions(of memberID: UUID) {
        for e in crew.entries where e.kind == .permission && e.memberID == memberID && e.permission?.answer == nil {
            if let i = crew.entries.firstIndex(where: { $0.id == e.id }) { crew.entries[i].permission?.answer = "expired" }
            permissionWaiters.removeValue(forKey: e.id)?.resume(returning: nil)
        }
        changed()
    }

    // MARK: Members

    func addMember(_ kind: CrewAgentKind, role: String? = nil) {
        guard !isEnded else { return }
        let m = CrewMember(kind: kind, name: crew.nextName(for: kind), role: role ?? kind.defaultRole, isLead: false)
        crew.members.append(m)
        status[m.id] = .idle
        noteTeamChange("\(m.name) joined the Crew (\(m.role)).")
    }

    func removeMember(_ id: UUID) {
        guard let m = crew.member(id), !m.isLead else { return }
        stop(id)
        agents.removeValue(forKey: id)?.close()
        crew.members.removeAll { $0.id == id }
        status[id] = nil
        noteTeamChange("\(m.name) left the Crew.")
    }

    func rename(_ id: UUID, name: String? = nil, role: String? = nil) {
        guard let i = crew.members.firstIndex(where: { $0.id == id }) else { return }
        if let name, !name.isEmpty, crew.member(named: name) == nil { crew.members[i].name = name }
        if let role, !role.isEmpty { crew.members[i].role = role }
        changed()
    }

    /// The lead hears about it with the next message.
    private func noteTeamChange(_ note: String) {
        append(CrewEntry(kind: .notice, text: note))
        briefed = false
    }

    // MARK: Running a turn

    private func enqueue(_ memberID: UUID, _ work: @escaping @MainActor () async -> Void) {
        let previous = queue[memberID]
        queue[memberID] = Task { @MainActor in
            await previous?.value
            await work()
        }
    }

    /// One prompt to one member, its words streamed to its current target. The stop reason,
    /// or the error that ended it.
    private func run(_ memberID: UUID, _ prompt: String) async -> Result<String, Error> {
        do {
            let agent = try await agent(for: memberID)
            status[memberID] = .working
            let stop = try await agent.prompt(prompt)
            if status[memberID] == .working || status[memberID] == .waiting { status[memberID] = .idle }
            target[memberID] = nil
            changed()
            return .success(stop)
        } catch {
            let why = (error as? ACPError)?.message ?? error.localizedDescription
            status[memberID] = .failed(why)
            target[memberID] = nil
            let name = crew.member(memberID)?.name ?? "?"
            append(CrewEntry(kind: .notice, memberID: memberID, text: "\(name): \(why)"))
            agents.removeValue(forKey: memberID)?.close()
            return .failure(error)
        }
    }

    private func agent(for memberID: UUID) async throws -> ACPAgent {
        if let a = agents[memberID] { return a }
        if let pending = opening[memberID] { return try await pending.value }
        guard let member = crew.member(memberID) else { throw ACPError(code: -1, message: "Unknown member") }
        status[memberID] = .starting
        let connection = try launcher.connection(for: member, crew: crew)
        let servers = launcher.servers(for: member, crew: crew, token: token)
        let meta = launcher.sessionMeta(for: member)
        let resume = crew.sessions[memberID.uuidString]
        connection.onRequest = { [weak self] method, params in
            guard method == "session/request_permission" else { return .failure(.methodNotFound) }
            guard let self else { return .success(ACPPermission.answer(nil)) }
            return .success(await self.ask(ACPPermission(params), from: memberID))
        }
        connection.onExit = { [weak self] status in
            Task { @MainActor in self?.exited(memberID, status: status) }
        }
        let folder = crew.folder
        let open = Task { () throws -> ACPAgent in
            let agent = ACPAgent(connection: connection)
            do {
                try await agent.open(directory: folder, mcpServers: servers, resume: resume, meta: meta)
            } catch {
                connection.stop()
                let detail = connection.recentErrors.split(separator: "\n").last.map(String.init) ?? ""
                throw ACPError(code: -1, message: detail.isEmpty ? "\(error)" : "\(error) — \(detail)")
            }
            return agent
        }
        opening[memberID] = open
        defer { opening[memberID] = nil }
        let agent = try await open.value
        // Listened to only now: a loaded session's replayed history isn't shown twice.
        connection.onNotification = { [weak self] method, params in
            guard method == "session/update" else { return }
            let update = ACPUpdate(params["update"] ?? .null)
            Task { @MainActor in self?.apply(update, from: memberID) }
        }
        agents[memberID] = agent
        crew.sessions[memberID.uuidString] = agent.sessionID
        if member.isLead && agent.resumed { briefed = true }
        changed()
        return agent
    }

    private func exited(_ memberID: UUID, status code: Int32) {
        guard agents[memberID] != nil else { return }
        agents[memberID] = nil
        if !isEnded, isBusy(memberID) {
            status[memberID] = .failed("stopped (\(code))")
        }
    }

    // MARK: What the agents say

    private func apply(_ update: ACPUpdate, from memberID: UUID) {
        switch update {
        case .message(let text):
            edit(memberID) { $0.text += text }
        case .toolCall(let id, let title, let kind, let status):
            // The lead's own crew calls show as task cards already.
            if title.contains("crew_") { return }
            edit(memberID) { $0.steps.append(CrewStep(id: id, title: title, kind: kind, status: status)) }
        case .toolCallUpdate(let id, let title, let status, _):
            edit(memberID, creating: false) { entry in
                guard let i = entry.steps.firstIndex(where: { $0.id == id }) else { return }
                if let title, !title.isEmpty { entry.steps[i].title = title }
                if let status { entry.steps[i].status = status }
            }
        case .thought, .plan, .other:
            return
        }
        // Saved as it streams (the store waits a moment and writes once).
        changed()
    }

    /// Changes the entry a member is writing to (a new one in the conversation if it has none).
    private func edit(_ memberID: UUID, creating: Bool = true, _ change: (inout CrewEntry) -> Void) {
        switch target[memberID] {
        case .main(let id):
            if let i = crew.entries.firstIndex(where: { $0.id == id }) { change(&crew.entries[i]); return }
        case .log(let id):
            if let i = crew.memberLogs[memberID]?.firstIndex(where: { $0.id == id }) {
                change(&crew.memberLogs[memberID]![i]); return
            }
        case nil:
            break
        }
        guard creating else { return }
        var entry = CrewEntry(kind: .agent, memberID: memberID)
        change(&entry)
        append(entry)
        target[memberID] = .main(entry.id)
    }

    private func append(_ entry: CrewEntry) {
        crew.entries.append(entry)
        changed()
    }

    private func changed() { onChange?(crew) }
}
