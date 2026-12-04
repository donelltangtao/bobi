import Foundation

// Runs a whole Crew on stand-in agents (tests/crew/mock-agent.mjs): the ACP connection, the
// lead's MCP tools through CrewBridge, parallel tasks, a permission card, @mentions, stopping.
// Built by scripts/test-crew.sh with CrewACP.swift, CrewModels.swift, CrewBridge.swift and
// CrewRuntime.swift (plus a stub for the one app type the models name).

enum SubscriptionCLI { case claude, codex, gemini }

@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ what: String, _ detail: @autoclosure () -> String = "") {
    if ok { print("  ok  \(what)") } else { failures += 1; print("  FAIL \(what) \(detail())") }
}

let args = CommandLine.arguments
let root = URL(fileURLWithPath: args[1])          // repo root
let work = URL(fileURLWithPath: args[2])          // a temp folder
let node = args[3]
let mock = root.appendingPathComponent("tests/crew/mock-agent.mjs").path
let mcpScript = root.appendingPathComponent("Bobi/Resources/crew/crew-mcp.mjs").path
let socketPath = work.appendingPathComponent("crew.sock").path

struct MockLauncher: CrewLauncher {
    let node: String, mock: String, mcp: String, socket: String, folder: URL
    var noLoad = false
    func connection(for member: CrewMember, crew: Crew) throws -> ACPConnection {
        var env = ProcessInfo.processInfo.environment
        if noLoad { env["MOCK_NO_LOAD"] = "1" }
        return ACPConnection(executable: URL(fileURLWithPath: node), arguments: [mock],
                             environment: env, directory: folder)
    }
    func servers(for member: CrewMember, crew: Crew, token: String) -> [JSONValue] {
        [ACPAgent.stdioServer(name: "crew", command: node, args: [mcp], env: [
            "BOBI_CREW_SOCKET": socket, "BOBI_CREW_ID": crew.id.uuidString, "BOBI_CREW_TOKEN": token,
            "BOBI_CREW_MEMBER": member.id.uuidString, "BOBI_CREW_ROLE": member.isLead ? "lead" : "member",
        ])]
    }
}

@MainActor
func until(_ seconds: Double = 15, _ what: String, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while !condition() {
        if Date() > end { print("  … timed out waiting for \(what)"); return false }
        try? await Task.sleep(for: .milliseconds(50))
    }
    return true
}

@MainActor
func runTests() async {
    print("models")
    var crew = Crew(name: "上线计划", folder: work.path, members: [
        CrewMember(kind: .codex, name: "Codex", role: "统筹", isLead: true),
        CrewMember(kind: .gemini, name: "Gemini", role: "搜资料", isLead: false),
        CrewMember(kind: .claude, name: "Claude", role: "写文案", isLead: false),
    ])
    check(crew.member(named: "gemini")?.name == "Gemini", "member by name, any case")
    check(crew.member(named: "@Claude")?.name == "Claude", "member by @name")
    check(crew.nextName(for: .gemini) == "Gemini 2", "second Gemini is Gemini 2")
    let (to, rest) = crew.addressee(of: "@Gemini 查一下竞品")
    check(to?.name == "Gemini" && rest == "查一下竞品", "@mention picks the member")
    check(crew.addressee(of: "@Codex 你好").0 == nil, "@lead is the lead")
    check(crew.addressee(of: "你好").0 == nil, "no mention goes to the lead")
    crew.members.append(CrewMember(kind: .gemini, name: "Gemini 2", role: "看图", isLead: false))
    check(crew.member(named: "gemini")?.name == "Gemini", "an exact name wins over the kind")
    check(crew.member(named: "GEMINI 2")?.name == "Gemini 2", "a numbered name")
    check(crew.addressee(of: "@Gemini 2 看看").0?.name == "Gemini 2", "longest name wins")
    crew.members.removeLast()
    let encoded = try? JSONEncoder().encode(crew)
    check(encoded.flatMap { try? JSONDecoder().decode(Crew.self, from: $0) } == crew, "a Crew round-trips through JSON")

    print("update parsing")
    check(JSONValue.decode(Data(#"{"id":0,"t":true,"n":1}"#.utf8)) == .object(["id": .number(0), "t": .bool(true), "n": .number(1)]),
          "0 and 1 stay numbers, true stays a boolean")
    let chunk = ACPUpdate(JSONValue.decode(Data(#"{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"你好"}}"#.utf8))!)
    check(chunk == .message("你好"), "message chunk")
    let perm = ACPPermission(JSONValue.decode(Data(#"{"sessionId":"s","toolCall":{"toolCallId":"x","title":"Edit a","kind":"edit"},"options":[{"optionId":"o1","name":"Allow","kind":"allow_once"},{"optionId":"o2","name":"No","kind":"reject_once"}]}"#.utf8))!)
    check(perm.option("allow_always")?.id == "o1", "allow_always falls back to allow_once")
    check(perm.option("reject_always")?.id == "o2", "reject_always falls back to reject_once")

    print("a Crew at work")
    let runtime = CrewRuntime(crew: crew, launcher: MockLauncher(node: node, mock: mock, mcp: mcpScript,
                                                                  socket: socketPath, folder: work))
    runtime.waitSlice = .seconds(5)
    let bridge = CrewBridge(path: socketPath) { call in await runtime.handle(call) }
    do { try bridge.start() } catch { check(false, "bridge starts", "\(error)"); return }
    defer { bridge.stop() }
    let lead = runtime.crew.lead!.id
    let gemini = runtime.crew.member(named: "Gemini")!.id

    runtime.send("你好")
    var ok = await until(15, "the lead's echo") { runtime.crew.entries.contains { $0.text.contains("ECHO: 用户：你好") } }
    check(ok, "the lead answers (briefing sent first, the message last)")
    let echo = runtime.crew.entries.first { $0.text.contains("ECHO") }
    check(echo?.memberID == lead, "the answer is the lead's")
    check(echo?.steps.first?.title == "Read README.md" && echo?.steps.first?.status == "completed", "its tool call shows as a step")
    ok = await until(5, "lead idle") { runtime.status[lead] == .idle }
    check(ok, "the lead is idle again")

    runtime.send("DELEGATE Gemini: 搜 3 个竞品\nDELEGATE Claude: 写一段文案")
    ok = await until(20, "the summary") { runtime.crew.entries.contains { $0.text.contains("SUMMARY") } }
    check(ok, "the lead sums up after crew_wait")
    check(runtime.crew.tasks.count == 2 && runtime.crew.tasks.allSatisfy { $0.status == .done }, "two tasks, both done",
          "\(runtime.crew.tasks.map { "\($0.id) \($0.status)" })")
    check(runtime.crew.tasks.first?.result == "DONE t1", "a task's result is what the member said",
          runtime.crew.tasks.first?.result ?? "")
    let summary = runtime.crew.entries.first { $0.text.contains("SUMMARY") }?.text ?? ""
    check(summary.contains("DONE t1") && summary.contains("DONE t2"), "the lead gets both results", summary)
    check(runtime.crew.entries.filter { $0.kind == .task }.count == 2, "two task cards in the conversation")
    check(runtime.crew.memberLogs[gemini]?.contains { $0.text == "DONE t1" } == true, "Gemini's column has its work")
    check(!runtime.crew.entries.contains { $0.steps.contains { $0.title.contains("crew_") } }, "crew tool calls aren't steps")

    print("the board")
    runtime.send("DELEGATE Claude: NOTE: 登录慢是数据库索引的问题\nDELEGATE Gemini: READBOARD 看看大家做了什么")
    ok = await until(20, "board round") { runtime.crew.entries.filter { $0.text.contains("SUMMARY") }.count == 2 }
    check(ok, "a second round runs")
    check(runtime.crew.notes.first?.text == "登录慢是数据库索引的问题", "a member's note is on the board",
          "\(runtime.crew.notes.map(\.text))")
    check(runtime.crew.notes.first?.memberID == runtime.crew.member(named: "Claude")?.id, "the note is signed by who wrote it")
    check(runtime.crew.tasks.last?.result.contains("SAW[DONE t1]") == true, "another member reads earlier results on the board",
          runtime.crew.tasks.last?.result ?? "")
    check(runtime.crew.markdown().contains("登录慢是数据库索引的问题") && runtime.crew.markdown().contains("DONE t1"),
          "CREW.md carries tasks and notes")
    check(runtime.crew.sessions.count == 3, "every member's session is kept", "\(runtime.crew.sessions.count)")

    let unknown = runtime.assign(to: "Kimi", "x")
    check(unknown.isError && unknown.text.contains("Gemini"), "an unknown member is refused with the list")

    runtime.send("ASK")
    ok = await until(10, "the card") { runtime.crew.waitingCount == 1 }
    check(ok, "a permission card waits")
    check(runtime.status[lead] == .waiting, "the lead waits for the user")
    if let card = runtime.crew.entries.last(where: { $0.kind == .permission }) {
        check(card.permission?.choices.count == 3, "the card has the agent's options")
        runtime.answer(card.id, .allow)
    }
    ok = await until(10, "the answer") { runtime.crew.entries.contains { $0.text.contains("PERMISSION yes") } }
    check(ok, "Allow sends allow_once")

    runtime.send("ASK")
    ok = await until(10, "second card") { runtime.crew.waitingCount == 1 }
    if let card = runtime.crew.entries.last(where: { $0.kind == .permission && $0.permission?.answer == nil }) {
        runtime.answer(card.id, .allowForCrew)
    }
    ok = await until(10, "always") { runtime.crew.entries.contains { $0.text.contains("PERMISSION always") } }
    check(ok, "Allow for this Crew sends allow_always")
    runtime.send("ASK")
    ok = await until(10, "auto") { runtime.crew.entries.filter { $0.text.contains("PERMISSION always") }.count == 2 }
    check(ok && runtime.crew.waitingCount == 0, "later questions are answered on their own")

    runtime.send("@Gemini 你好")
    ok = await until(10, "Gemini's echo") { runtime.crew.entries.contains { $0.memberID == gemini && $0.text.contains("ECHO: 你好") } }
    check(ok, "@Gemini talks to Gemini directly")
    check(runtime.crew.entries.last(where: { $0.kind == .user })?.toMemberID == gemini, "the message is marked as to Gemini")

    runtime.send("@Gemini SLOW")
    ok = await until(10, "Gemini working") { runtime.status[gemini] == .working }
    runtime.stop(gemini)
    ok = await until(10, "stopped") { runtime.crew.entries.contains { $0.text.contains("STOPPED") } }
    check(ok, "Stop cancels the turn")

    print("remembering after a restart")
    runtime.suspend()
    var saved = runtime.crew
    saved.closeWhatNobodyRuns()
    let reopened = CrewRuntime(crew: saved, launcher: MockLauncher(node: node, mock: mock, mcp: mcpScript,
                                                                    socket: socketPath, folder: work))
    reopened.waitSlice = .seconds(5)
    let bridge2 = CrewBridge(path: socketPath) { call in await reopened.handle(call) }
    bridge.stop()
    try? bridge2.start()
    reopened.send("还记得吗")
    ok = await until(15, "resumed echo") { reopened.crew.entries.contains { $0.text == "ECHO: 还记得吗" } }
    check(ok, "a loaded session gets the message alone (no second briefing)",
          reopened.crew.entries.last?.text ?? "")
    check(!reopened.crew.entries.contains { $0.text.contains("REPLAYED") }, "the replayed history isn't shown again")
    reopened.end()
    bridge2.stop()

    var fresh = saved
    fresh.sessions = [:]
    let noLoad = CrewRuntime(crew: fresh, launcher: MockLauncher(node: node, mock: mock, mcp: mcpScript,
                                                                  socket: socketPath, folder: work, noLoad: true))
    let bridge3 = CrewBridge(path: socketPath) { call in await noLoad.handle(call) }
    try? bridge3.start()
    noLoad.send("接着做")
    ok = await until(15, "recap echo") { noLoad.crew.entries.contains { $0.text.hasPrefix("HISTORY ECHO: 用户：接着做") } }
    check(ok, "a new session gets the briefing and what was said before", noLoad.crew.entries.last?.text ?? "")
    noLoad.end()
    bridge3.stop()
    try? bridge.start()

    runtime.addMember(.claude)
    check(runtime.crew.members.last?.name == "Claude 2", "a second Claude joins as Claude 2")
    check(runtime.crew.entries.last?.kind == .notice, "the join is noted")

    runtime.end()
    check(runtime.isEnded, "the Crew ends")
    let late = await runtime.handle(CrewToolCall(crewID: runtime.crew.id, token: runtime.token, tool: "crew_members", args: .object([:])))
    check(late.isError, "tools refuse once the Crew has ended")
    let wrong = await CrewRuntime(crew: crew, launcher: MockLauncher(node: node, mock: mock, mcp: mcpScript, socket: socketPath, folder: work))
        .handle(CrewToolCall(crewID: crew.id, token: "nope", tool: "crew_members", args: .object([:])))
    check(wrong.isError, "a wrong token is refused")
}

@main
enum CrewTestMain {
    @MainActor static func main() async {
        await runTests()
        print(failures == 0 ? "All Crew tests passed." : "\(failures) Crew test(s) failed.")
        exit(failures == 0 ? 0 : 1)
    }
}
