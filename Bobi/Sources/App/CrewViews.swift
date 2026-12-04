import AppKit
import SwiftUI

// MARK: - Crew: the pages
//
// Crew home (new Crew, the open ones, the ended ones), the new-Crew sheet, and a Crew's own
// view: the members' bar, the conversation (or one column per member), the task board, the
// questions, and the box to write to the lead or to one member. A Crew can also open in a
// window of its own, so several sit side by side.

// MARK: Colours and faces

enum CrewLook {
    /// The member's colour: its agent's, a little lighter for a second one of the same kind.
    static func color(_ member: CrewMember, in crew: Crew) -> Color {
        let same = crew.members.filter { $0.kind == member.kind }
        let index = same.firstIndex { $0.id == member.id } ?? 0
        let base = Color(hex: member.kind.colorHex)
        return index == 0 ? base : base.opacity(max(0.55, 1 - Double(index) * 0.2))
    }
}

/// A Bobi's face, flat: a coloured ball with two eyes (light enough for long lists).
struct CrewFace: View {
    let color: Color
    var size: CGFloat = 26

    var body: some View {
        ZStack {
            Circle().fill(color)
            HStack(spacing: size * 0.16) {
                Capsule().fill(Color.black.opacity(0.82)).frame(width: size * 0.15, height: size * 0.22)
                Capsule().fill(Color.black.opacity(0.82)).frame(width: size * 0.15, height: size * 0.22)
            }
            .offset(y: size * 0.06)
        }
        .frame(width: size, height: size)
    }
}

private struct CrewStatusDot: View {
    let status: CrewMemberStatus
    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7)
    }
    private var color: Color {
        switch status {
        case .idle: HubTheme.muted
        case .starting, .working: HubTheme.green
        case .waiting: HubTheme.accent
        case .failed: HubTheme.red
        }
    }
}

// MARK: - Sidebar

/// Under "Home": the open Crews, with what waits for you.
struct CrewSidebarRows: View {
    @ObservedObject var router: HubRouter
    @ObservedObject private var store = CrewStore.shared

    var body: some View {
        ForEach(store.open.prefix(8)) { crew in
            let selected = router.page == .crewRoom && router.crewID == crew.id
            Button { router.crewID = crew.id; router.page = .crewRoom } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(crew.waitingCount > 0 ? HubTheme.accent : (crew.tasks.contains { $0.status == .running } ? HubTheme.green : HubTheme.muted))
                        .frame(width: 6, height: 6)
                        .frame(width: 20)
                    Text(crew.name)
                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if crew.waitingCount > 0 {
                        Text("\(crew.waitingCount)")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(HubTheme.onAccent)
                            .padding(.horizontal, 6).frame(height: 16)
                            .background(Capsule().fill(HubTheme.accent))
                    }
                }
                .foregroundColor(selected ? HubTheme.text : Color(hex: "#B7BBC2"))
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(selected ? 0.08 : 0)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Home

struct HubCrewHomePage: View {
    @ObservedObject var router: HubRouter
    @ObservedObject private var store = CrewStore.shared
    @State private var creating = false
    @State private var showEnded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HubHero(page: .crewHome, title: "Crew",
                        subtitle: String(localized: "crew.home.subtitle",
                                         defaultValue: "Several agents, one lead. Say what you want; they split the work.")) {
                    EmptyView()
                }
                HStack {
                    Text(String(localized: "crew.home.open", defaultValue: "Open"))
                        .font(.system(size: 18, weight: .bold))
                    Spacer()
                    Button { creating = true } label: {
                        Label(String(localized: "crew.new", defaultValue: "New Crew"), systemImage: "plus")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(HubTheme.onAccent)
                            .padding(.horizontal, 16).frame(height: 34)
                            .background(RoundedRectangle(cornerRadius: 10).fill(HubTheme.accent))
                    }
                    .buttonStyle(.plain)
                }
                if store.open.isEmpty {
                    HubEmptyState(text: String(localized: "crew.home.empty",
                        defaultValue: "No Crew yet. Start one: pick a lead, add a few members, and tell the lead your goal."))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
                        ForEach(store.open) { crew in
                            CrewCard(crew: crew) { router.crewID = crew.id; router.page = .crewRoom }
                        }
                    }
                }
                CrewMemoryCard()
                if !store.ended.isEmpty {
                    DisclosureGroup(isExpanded: $showEnded) {
                        VStack(spacing: 6) {
                            ForEach(store.ended) { crew in
                                CrewEndedRow(crew: crew) { router.crewID = crew.id; router.page = .crewRoom }
                            }
                        }
                        .padding(.top, 8)
                    } label: {
                        Text(String(format: String(localized: "crew.home.ended %lld", defaultValue: "Ended (%lld)"), store.ended.count))
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .tint(HubTheme.secondary)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
        }
        .sheet(isPresented: $creating) {
            CrewNewSheet { crew in
                creating = false
                if let crew { router.crewID = crew.id; router.page = .crewRoom }
            }
        }
    }
}

private struct CrewFaces: View {
    let crew: Crew
    var size: CGFloat = 30
    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(crew.members.prefix(5)) { m in
                CrewFace(color: CrewLook.color(m, in: crew), size: size)
                    .overlay(Circle().strokeBorder(HubTheme.card, lineWidth: 2))
            }
        }
    }
}

private struct CrewCard: View {
    let crew: Crew
    let open: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    CrewFaces(crew: crew, size: 34)
                    Spacer()
                    if crew.waitingCount > 0 {
                        Text("\(crew.waitingCount)")
                            .font(.system(size: 11, weight: .bold)).foregroundColor(HubTheme.onAccent)
                            .padding(.horizontal, 7).frame(height: 18)
                            .background(Capsule().fill(HubTheme.accent))
                    }
                }
                Text(crew.name).font(.system(size: 16, weight: .bold)).lineLimit(1)
                HStack(spacing: 6) {
                    Circle().fill(stateColor).frame(width: 7, height: 7)
                    Text(stateText).font(.system(size: 12.5)).foregroundColor(stateColor)
                }
                Text(lastLine)
                    .font(.system(size: 12.5)).foregroundColor(HubTheme.secondary)
                    .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(HubTheme.card))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(hover ? 0.14 : 0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }

    private var running: Bool { crew.tasks.contains { $0.status == .running } }
    private var stateColor: Color { crew.waitingCount > 0 ? HubTheme.accent : (running ? HubTheme.green : HubTheme.secondary) }
    private var stateText: String {
        if crew.waitingCount > 0 { return String(localized: "crew.state.waiting", defaultValue: "Waiting for you") }
        if running { return String(localized: "crew.state.working", defaultValue: "Working") }
        return String(localized: "crew.state.idle", defaultValue: "Ready")
    }
    private var lastLine: String {
        crew.entries.last { !$0.text.isEmpty }?.text.replacingOccurrences(of: "\n", with: " ")
            ?? String(localized: "crew.card.empty", defaultValue: "Nothing said yet.")
    }
}

private struct CrewEndedRow: View {
    let crew: Crew
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                CrewFaces(crew: crew, size: 22)
                Text(crew.name).font(.system(size: 13.5, weight: .medium))
                Spacer()
                Text(crew.created, format: .dateTime.month().day())
                    .font(.system(size: 12)).foregroundColor(HubTheme.secondary)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundColor(HubTheme.muted)
            }
            .padding(.horizontal, 14).frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(HubTheme.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(String(localized: "crew.delete", defaultValue: "Delete"), role: .destructive) {
                CrewStore.shared.delete(crew.id)
            }
        }
    }
}

/// The memory every Crew shares: how much it holds, where it is, a way to start over.
private struct CrewMemoryCard: View {
    @State private var stats = CrewStore.memoryStats()
    @State private var confirm = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "brain")
                .font(.system(size: 18, weight: .medium)).foregroundColor(Color(hex: "#A78BFA"))
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: "#A78BFA").opacity(0.14)))
            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "crew.memory", defaultValue: "Long-term memory")).font(.system(size: 14, weight: .semibold))
                Text(stats.entities == 0
                     ? String(localized: "crew.memory.empty", defaultValue: "Empty for now. Crews fill it as they work.")
                     : String(format: String(localized: "crew.memory.count %lld %lld", defaultValue: "%lld things, %lld facts, shared by every Crew"),
                              stats.entities, stats.facts))
                    .font(.system(size: 12)).foregroundColor(HubTheme.secondary)
            }
            Spacer()
            Button(String(localized: "crew.memory.show", defaultValue: "Show file")) {
                NSWorkspace.shared.activateFileViewerSelecting([CrewAgentLauncher.memoryFile])
            }
            .disabled(stats.entities == 0)
            Button(String(localized: "crew.memory.clear", defaultValue: "Forget all…")) { confirm = true }
                .disabled(stats.entities == 0)
        }
        .controlSize(.small)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(HubTheme.card))
        .onAppear { stats = CrewStore.memoryStats() }
        .alert(String(localized: "crew.memory.clear.confirm", defaultValue: "Forget everything the Crews remember?"), isPresented: $confirm) {
            Button(String(localized: "crew.memory.clear.do", defaultValue: "Forget"), role: .destructive) {
                CrewStore.clearMemory()
                stats = CrewStore.memoryStats()
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "crew.memory.clear.message", defaultValue: "A dated copy of the file is kept next to it."))
        }
    }
}

// MARK: - New Crew

struct CrewNewSheet: View {
    let done: (Crew?) -> Void
    @State private var name = CrewStore.shared.suggestedName
    @State private var lead: CrewAgentKind = .codex
    @State private var members: [CrewMember] = [
        CrewMember(kind: .gemini, name: "Gemini", role: CrewAgentKind.gemini.defaultRole, isLead: false),
    ]
    @State private var folder: URL?
    @AppStorage("crew.memory.default") private var memory = true
    @State private var installing = false
    @State private var problem: String?

    private var workspace: URL {
        folder ?? CrewStore.defaultWorkspace.appendingPathComponent(name.isEmpty ? "Crew" : name, isDirectory: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(String(localized: "crew.new", defaultValue: "New Crew")).font(.system(size: 22, weight: .bold))
                Spacer()
                Button { done(nil) } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)) }
                    .buttonStyle(.plain).foregroundColor(HubTheme.secondary)
            }
            field(String(localized: "crew.new.name", defaultValue: "Name")) {
                TextField("", text: $name).textFieldStyle(.plain)
                    .padding(.horizontal, 12).frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 9).fill(HubTheme.field))
            }
            step(1, String(localized: "crew.new.lead", defaultValue: "Pick the lead"))
            HStack(spacing: 10) {
                ForEach(CrewAgentKind.allCases) { kind in leadCard(kind) }
            }
            step(2, String(localized: "crew.new.members", defaultValue: "Add members"))
            VStack(spacing: 8) {
                ForEach($members) { $m in
                    HStack(spacing: 10) {
                        CrewFace(color: Color(hex: m.kind.colorHex), size: 24)
                        Text(m.name).font(.system(size: 13.5, weight: .semibold)).frame(width: 82, alignment: .leading)
                        TextField(String(localized: "crew.new.role", defaultValue: "What it does"), text: $m.role)
                            .textFieldStyle(.plain)
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.field))
                        if !CLILocator.shared.isInstalled(m.kind.cli) {
                            Text(String(localized: "crew.not-installed", defaultValue: "Not installed"))
                                .font(.system(size: 11)).foregroundColor(HubTheme.red)
                        }
                        Button { members.removeAll { $0.id == m.id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).foregroundColor(HubTheme.secondary)
                    }
                }
                HStack {
                    Menu {
                        ForEach(CrewAgentKind.allCases) { kind in
                            Button(kind.displayName) { addMember(kind) }
                        }
                    } label: {
                        Label(String(localized: "crew.new.add-member", defaultValue: "Add member"), systemImage: "plus")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    Spacer()
                }
            }
            step(3, String(localized: "crew.new.folder", defaultValue: "Work folder"))
            HStack(spacing: 8) {
                Label((workspace.path as NSString).abbreviatingWithTildeInPath, systemImage: "folder")
                    .font(.system(size: 12.5)).lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 9).fill(HubTheme.field))
                Button(String(localized: "crew.new.choose-folder", defaultValue: "Choose…")) { chooseFolder() }
            }
            Toggle(isOn: $memory) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "crew.new.memory", defaultValue: "Long-term memory"))
                        .font(.system(size: 13, weight: .semibold))
                    Text(String(localized: "crew.new.memory.detail",
                        defaultValue: "Every Crew shares one memory on this Mac: what you prefer, your projects, past decisions. Members look things up before they start and note what's worth keeping."))
                        .font(.system(size: 11.5)).foregroundColor(HubTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
            if !needsAdapters.isEmpty {
                Text(String(format: String(localized: "crew.new.adapters %@",
                    defaultValue: "First time with %@: Bobi installs its connector from npm (about 70 MB). It runs the tool you already have, signed in with your own account."),
                    needsAdapters.map(\.displayName).joined(separator: ", ")))
                    .font(.system(size: 11.5)).foregroundColor(HubTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(String(localized: "crew.new.cloud",
                        defaultValue: "The agents run on your Mac with your own accounts; what you write to them goes to their AI services."))
                .font(.system(size: 11.5)).foregroundColor(HubTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(problem).font(.system(size: 12)).foregroundColor(HubTheme.red)
            }
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) { done(nil) }.keyboardShortcut(.cancelAction)
                Button { start() } label: {
                    HStack(spacing: 6) {
                        if installing { ProgressView().controlSize(.small) }
                        Text(installing ? String(localized: "crew.new.installing", defaultValue: "Installing…")
                             : String(localized: "crew.new.start", defaultValue: "Start"))
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(HubTheme.onAccent)
                    .padding(.horizontal, 18).frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 9).fill(HubTheme.accent.opacity(canStart ? 1 : 0.4)))
                }
                .buttonStyle(.plain)
                .disabled(!canStart || installing)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(26)
        .frame(width: 640)
        .background(HubTheme.panel)
        .preferredColorScheme(.dark)
    }

    private var everyone: [CrewAgentKind] { [lead] + members.map(\.kind) }
    private var needsAdapters: [CrewAgentKind] {
        Array(Set(everyone)).filter(CrewAgentLauncher.needsAdapter).sorted { $0.rawValue < $1.rawValue }
    }
    private var canStart: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && everyone.allSatisfy { CLILocator.shared.isInstalled($0.cli) }
    }

    private func leadCard(_ kind: CrewAgentKind) -> some View {
        let selected = lead == kind
        let installed = CLILocator.shared.isInstalled(kind.cli)
        return Button { lead = kind } label: {
            VStack(spacing: 8) {
                CrewFace(color: Color(hex: kind.colorHex), size: 40)
                Text(kind.displayName).font(.system(size: 13, weight: .semibold))
                if !installed {
                    Text(String(localized: "crew.not-installed", defaultValue: "Not installed"))
                        .font(.system(size: 10.5)).foregroundColor(HubTheme.red)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 104)
            .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Color(hex: kind.colorHex).opacity(0.12) : HubTheme.card))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .strokeBorder(selected ? Color(hex: kind.colorHex) : Color.white.opacity(0.06), lineWidth: selected ? 1.5 : 1))
            .overlay(alignment: .topTrailing) {
                if selected {
                    Label(String(localized: "crew.lead", defaultValue: "Lead"), systemImage: "crown.fill")
                        .font(.system(size: 10, weight: .semibold)).foregroundColor(Color(hex: "#F7B32B"))
                        .padding(8)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func step(_ n: Int, _ title: String) -> some View {
        HStack(spacing: 8) {
            Text("\(n)").font(.system(size: 11, weight: .bold))
                .frame(width: 20, height: 20).background(Circle().fill(HubTheme.field))
            Text(title).font(.system(size: 15, weight: .bold))
        }
    }

    private func field<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12)).foregroundColor(HubTheme.secondary)
            content()
        }
    }

    private func addMember(_ kind: CrewAgentKind) {
        var probe = Crew(name: "", folder: "", members: [CrewMember(kind: lead, name: lead.shortName, role: "", isLead: true)] + members)
        let m = CrewMember(kind: kind, name: probe.nextName(for: kind), role: kind.defaultRole, isLead: false)
        probe.members.append(m)
        members.append(m)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "crew.new.choose-folder", defaultValue: "Choose…")
        if panel.runModal() == .OK { folder = panel.url }
    }

    private func start() {
        problem = nil
        let leadMember = CrewMember(kind: lead, name: lead.shortName, role: String(localized: "crew.role.lead",
                                    defaultValue: "Splits the work and sums up"), isLead: true)
        // A member with the lead's own name becomes "Codex 2".
        var crew = Crew(name: "", folder: "", members: [leadMember])
        for m in members {
            var renamed = m
            if crew.members.contains(where: { $0.name == m.name }) { renamed.name = crew.nextName(for: m.kind) }
            crew.members.append(renamed)
        }
        let all = crew.members
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let dir = workspace
        let useMemory = memory
        installing = !needsAdapters.isEmpty || (useMemory && !CrewAgentLauncher.memoryInstalled)
        Task { @MainActor in
            do {
                try await CrewAgentLauncher.installAdapters(Array(Set(all.map(\.kind))), memory: useMemory)
                installing = false
                done(CrewStore.shared.create(name: trimmed, folder: dir, members: all, memory: useMemory))
            } catch {
                installing = false
                problem = "\(error)"
            }
        }
    }
}

// MARK: - A Crew

struct HubCrewRoomPage: View {
    @ObservedObject var router: HubRouter
    var body: some View {
        if let id = router.crewID, CrewStore.shared.crew(id) != nil {
            CrewRoomContainer(id: id, popped: false)
                .id(id)
        } else {
            HubEmptyState(text: String(localized: "crew.gone", defaultValue: "This Crew isn't here any more."))
                .frame(maxHeight: .infinity)
        }
    }
}

/// A Crew, live when it is open, read-only once it has ended.
struct CrewRoomContainer: View {
    let id: UUID
    let popped: Bool
    @ObservedObject private var store = CrewStore.shared

    var body: some View {
        if let runtime = store.runtime(id) {
            CrewLiveRoom(runtime: runtime, popped: popped)
        } else if let crew = store.crew(id) {
            CrewRoomView(crew: crew, status: [:], runtime: nil, popped: popped)
        }
    }
}

private struct CrewLiveRoom: View {
    @ObservedObject var runtime: CrewRuntime
    let popped: Bool
    var body: some View {
        CrewRoomView(crew: runtime.crew, status: runtime.status, runtime: runtime, popped: popped)
    }
}

struct CrewRoomView: View {
    let crew: Crew
    let status: [UUID: CrewMemberStatus]
    let runtime: CrewRuntime?
    let popped: Bool

    @AppStorage("crew.view.columns") private var columns = false
    @AppStorage("crew.view.board") private var showBoard = true
    @State private var draft = ""
    /// The member written to (side by side: the column picked; nil = the lead).
    @State private var addressee: UUID?
    @State private var confirmEnd = false

    private var live: Bool { runtime != nil && crew.ended == nil }

    var body: some View {
        VStack(spacing: 0) {
            header
            memberBar
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 12) {
                    if columns { columnsView } else { conversation }
                    if live { composer } else { endedNote }
                }
                if showBoard && !columns {
                    CrewTaskBoard(crew: crew, runtime: runtime)
                        .frame(width: 250)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
        }
        .background(HubTheme.panel)
        .alert(String(localized: "crew.end.confirm", defaultValue: "End this Crew?"), isPresented: $confirmEnd) {
            Button(String(localized: "crew.end", defaultValue: "End Crew"), role: .destructive) { CrewStore.shared.end(crew.id) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "crew.end.message", defaultValue: "Every agent stops. The conversation stays under Ended."))
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            Text(crew.name).font(.system(size: 20, weight: .bold)).lineLimit(1)
            if crew.ended != nil {
                Text(String(localized: "crew.ended", defaultValue: "Ended"))
                    .font(.system(size: 11, weight: .semibold)).foregroundColor(HubTheme.secondary)
                    .padding(.horizontal, 8).frame(height: 20)
                    .background(Capsule().fill(HubTheme.field))
            }
            Spacer()
            Picker("", selection: $columns) {
                Text(String(localized: "crew.view.conversation", defaultValue: "Conversation")).tag(false)
                Text(String(localized: "crew.view.columns", defaultValue: "Side by side")).tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 200)
            Menu {
                if !columns {
                    Button(showBoard ? String(localized: "crew.board.hide", defaultValue: "Hide task board")
                           : String(localized: "crew.board.show", defaultValue: "Show task board")) { showBoard.toggle() }
                }
                if !popped {
                    Button(String(localized: "crew.window", defaultValue: "Open in its own window")) { CrewWindows.shared.open(crew.id) }
                }
                Button(String(localized: "crew.folder", defaultValue: "Show work folder")) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: crew.folder))
                }
                if live {
                    Divider()
                    Button(String(localized: "crew.stop-all", defaultValue: "Stop everyone")) { runtime?.stopAll() }
                    Button(String(localized: "crew.end", defaultValue: "End Crew"), role: .destructive) { confirmEnd = true }
                } else {
                    Divider()
                    Button(String(localized: "crew.delete", defaultValue: "Delete"), role: .destructive) { CrewStore.shared.delete(crew.id) }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .padding(.horizontal, 20)
        .padding(.top, popped ? 34 : 20)
        .padding(.bottom, 14)
    }

    // MARK: Members

    private var memberBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(crew.members) { m in
                    CrewMemberChip(member: m, color: CrewLook.color(m, in: crew), status: status[m.id] ?? .idle,
                                   selected: columns && (addressee ?? crew.lead?.id) == m.id,
                                   runtime: live ? runtime : nil) {
                        addressee = m.isLead ? nil : m.id
                    }
                }
                if live {
                    Menu {
                        ForEach(CrewAgentKind.allCases) { kind in
                            Button(kind.displayName) { runtime?.addMember(kind) }
                                .disabled(!CrewAgentLauncher.isReady(kind))
                        }
                        Divider()
                        Button(String(localized: "crew.ask-lead", defaultValue: "Or ask the lead to find someone →")) {
                            addressee = nil
                            draft = String(localized: "crew.ask-lead.draft", defaultValue: "Add a member to the Crew who is good at ")
                        }
                    } label: {
                        Label(String(localized: "crew.member.add", defaultValue: "Member"), systemImage: "plus")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(HubTheme.secondary)
                            .padding(.horizontal, 16).frame(height: 40)
                            .overlay(RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundColor(Color.white.opacity(0.25)))
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }
            }
        }
    }

    // MARK: Conversation

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if crew.entries.isEmpty {
                        CrewGreeting(lead: crew.lead, color: crew.lead.map { CrewLook.color($0, in: crew) } ?? HubTheme.accent) { draft = $0 }
                    }
                    ForEach(crew.entries) { entry in
                        CrewEntryView(entry: entry, crew: crew, runtime: live ? runtime : nil)
                            .id(entry.id)
                    }
                    if let lead = crew.lead, status[lead.id] == .starting || status[lead.id] == .working {
                        CrewTyping(member: lead, color: CrewLook.color(lead, in: crew), starting: status[lead.id] == .starting)
                            .id("typing")
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(18)
            }
            .background(RoundedRectangle(cornerRadius: 18).fill(Color.black.opacity(0.35)))
            .onChange(of: crew.entries.count) { withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: crew.entries.last?.text.count) { proxy.scrollTo("end", anchor: .bottom) }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    private var columnsView: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(crew.members) { m in
                CrewColumn(member: m, crew: crew, color: CrewLook.color(m, in: crew), status: status[m.id] ?? .idle,
                           selected: (addressee ?? crew.lead?.id) == m.id, runtime: live ? runtime : nil) {
                    addressee = m.isLead ? nil : m.id
                }
            }
        }
    }

    // MARK: Writing

    private var composer: some View {
        let to = crew.member(addressee) ?? crew.lead
        return VStack(alignment: .leading, spacing: 8) {
            TextField(placeholder(to), text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .lineLimit(1...6)
                .onSubmit(send)
            HStack(spacing: 10) {
                if let to, !to.isLead {
                    HStack(spacing: 5) {
                        CrewFace(color: CrewLook.color(to, in: crew), size: 14)
                        Text(String(format: String(localized: "crew.to %@", defaultValue: "To %@"), to.name))
                            .font(.system(size: 11.5, weight: .medium))
                        Button { addressee = nil } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                            .buttonStyle(.plain)
                    }
                    .foregroundColor(HubTheme.secondary)
                    .padding(.horizontal, 8).frame(height: 22)
                    .background(Capsule().fill(HubTheme.field))
                }
                Spacer()
                Text(String(format: String(localized: "crew.tasks.count %lld %lld", defaultValue: "%lld tasks · up to %lld per message"),
                            crew.tasks.count, crew.taskLimit))
                    .font(.system(size: 11.5)).foregroundColor(HubTheme.muted)
                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 13, weight: .bold)).foregroundColor(HubTheme.onAccent)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(HubTheme.accent.opacity(canSend ? 1 : 0.35)))
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(HubTheme.card))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.08)))
    }

    private func placeholder(_ to: CrewMember?) -> String {
        if let to, !to.isLead {
            return String(format: String(localized: "crew.placeholder.member %@", defaultValue: "Write to %@…"), to.name)
        }
        return String(localized: "crew.placeholder", defaultValue: "Tell the lead your goal, or @ a member…")
    }

    private var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send() {
        guard canSend, let runtime else { return }
        var text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = crew.member(addressee), !m.isLead, !text.hasPrefix("@") { text = "@\(m.name) " + text }
        runtime.send(text)
        draft = ""
    }

    private var endedNote: some View {
        Text(String(localized: "crew.ended.note", defaultValue: "This Crew has ended. Start a new one from Crew's home."))
            .font(.system(size: 12.5)).foregroundColor(HubTheme.secondary)
            .frame(maxWidth: .infinity).padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(HubTheme.card))
    }
}

// MARK: - Pieces of a Crew

private struct CrewMemberChip: View {
    let member: CrewMember
    let color: Color
    let status: CrewMemberStatus
    let selected: Bool
    let runtime: CrewRuntime?
    let pick: () -> Void
    @State private var hover = false
    @State private var editing = false
    @State private var role = ""

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 9) {
                CrewFace(color: color, size: 24)
                if member.isLead {
                    Image(systemName: "crown.fill").font(.system(size: 10)).foregroundColor(Color(hex: "#F7B32B"))
                }
                Text(member.name).font(.system(size: 13.5, weight: .semibold))
                Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 14)
                Text(member.role).font(.system(size: 12.5)).foregroundColor(HubTheme.secondary).lineLimit(1)
                CrewStatusDot(status: status)
                if hover, runtime != nil, !member.isLead {
                    Button { runtime?.removeMember(member.id) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                        .buttonStyle(.plain).foregroundColor(HubTheme.secondary)
                }
            }
            .foregroundColor(HubTheme.text)
            .padding(.horizontal, 12).frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(selected ? 0.2 : 0.09)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(color.opacity(selected || member.isLead ? 0.8 : 0.25), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(failure ?? member.role)
        .contextMenu {
            if runtime != nil {
                Button(String(localized: "crew.member.role", defaultValue: "Change what it does…")) { role = member.role; editing = true }
                if !member.isLead {
                    Button(String(localized: "crew.member.remove", defaultValue: "Remove from Crew"), role: .destructive) {
                        runtime?.removeMember(member.id)
                    }
                }
            }
        }
        .popover(isPresented: $editing) {
            VStack(alignment: .leading, spacing: 10) {
                Text(member.name).font(.system(size: 13, weight: .semibold))
                TextField("", text: $role).textFieldStyle(.roundedBorder).frame(width: 240)
                    .onSubmit { runtime?.rename(member.id, role: role); editing = false }
            }
            .padding(14)
        }
    }

    private var failure: String? {
        if case .failed(let why) = status { return why }
        return nil
    }
}

private struct CrewGreeting: View {
    let lead: CrewMember?
    let color: Color
    let pick: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                CrewFace(color: color, size: 30)
                Text(String(format: String(localized: "crew.greeting %@",
                    defaultValue: "Hi, I'm %@, this Crew's lead. Tell me what you want done; I'll hand out the work."),
                    lead?.name ?? ""))
                    .font(.system(size: 14))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                ForEach(examples, id: \.self) { e in
                    Button { pick(e) } label: {
                        Text(e).font(.system(size: 12)).foregroundColor(HubTheme.body).lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).fill(HubTheme.card))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.bottom, 6)
    }

    private var examples: [String] {
        [String(localized: "crew.example.1", defaultValue: "Compare three tools for this job and recommend one"),
         String(localized: "crew.example.2", defaultValue: "Draft a launch plan, then have someone review it"),
         String(localized: "crew.example.3", defaultValue: "Read the files in the work folder and sum them up")]
    }
}

private struct CrewTyping: View {
    let member: CrewMember
    let color: Color
    let starting: Bool
    var body: some View {
        HStack(spacing: 8) {
            CrewFace(color: color, size: 22)
            ProgressView().controlSize(.small)
            Text(starting ? String(format: String(localized: "crew.starting %@", defaultValue: "Starting %@…"), member.name)
                 : String(format: String(localized: "crew.working %@", defaultValue: "%@ is working…"), member.name))
                .font(.system(size: 12)).foregroundColor(HubTheme.secondary)
        }
    }
}

struct CrewEntryView: View {
    let entry: CrewEntry
    let crew: Crew
    let runtime: CrewRuntime?

    var body: some View {
        switch entry.kind {
        case .user: user
        case .agent: agent
        case .task: CrewTaskCard(entry: entry, crew: crew, runtime: runtime)
        case .permission: CrewPermissionView(entry: entry, crew: crew, runtime: runtime)
        case .notice:
            Text(entry.text)
                .font(.system(size: 11.5)).foregroundColor(HubTheme.muted)
                .frame(maxWidth: .infinity)
        }
    }

    private var user: some View {
        HStack {
            Spacer(minLength: 80)
            VStack(alignment: .trailing, spacing: 4) {
                if let to = crew.member(entry.toMemberID) {
                    Text(String(format: String(localized: "crew.to %@", defaultValue: "To %@"), to.name))
                        .font(.system(size: 10.5, weight: .medium)).foregroundColor(HubTheme.secondary)
                }
                Text(entry.text)
                    .font(.system(size: 14)).textSelection(.enabled)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.1)))
            }
        }
    }

    @ViewBuilder private var agent: some View {
        if let m = crew.member(entry.memberID), !(entry.text.isEmpty && entry.steps.isEmpty) {
            HStack(alignment: .top, spacing: 10) {
                CrewFace(color: CrewLook.color(m, in: crew), size: 28)
                VStack(alignment: .leading, spacing: 6) {
                    Text(m.name).font(.system(size: 12, weight: .semibold)).foregroundColor(HubTheme.secondary)
                    if !entry.steps.isEmpty { CrewSteps(steps: entry.steps) }
                    if !entry.text.isEmpty {
                        ChatMarkdownView(markdown: entry.text)
                            .font(.system(size: 14))
                            .textSelection(.enabled)
                    }
                }
                Spacer(minLength: 40)
            }
        }
    }
}

/// What an agent did, folded to one line ("Read 3 files, searched twice"), unfolded on click.
private struct CrewSteps: View {
    let steps: [CrewStep]
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Text(summary).font(.system(size: 12))
                    if steps.contains(where: { $0.status == "in_progress" || $0.status == "pending" }) {
                        ProgressView().controlSize(.mini)
                    }
                }
                .foregroundColor(HubTheme.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                ForEach(steps) { s in
                    HStack(spacing: 6) {
                        Image(systemName: icon(s.kind)).font(.system(size: 10)).frame(width: 14)
                        Text(s.title).font(.system(size: 11.5)).lineLimit(1).truncationMode(.middle)
                        if s.status == "failed" { Image(systemName: "xmark").font(.system(size: 9)).foregroundColor(HubTheme.red) }
                    }
                    .foregroundColor(HubTheme.muted)
                    .padding(.leading, 15)
                }
            }
        }
    }

    private var summary: String {
        var parts: [String] = []
        let count = { (kinds: Set<String>) in steps.filter { kinds.contains($0.kind) }.count }
        let read = count(["read"]), edit = count(["edit", "delete", "move"]), search = count(["search", "fetch"]),
            run = count(["execute"])
        if read > 0 { parts.append(String(format: String(localized: "crew.steps.read %lld", defaultValue: "read %lld"), read)) }
        if edit > 0 { parts.append(String(format: String(localized: "crew.steps.edit %lld", defaultValue: "changed %lld"), edit)) }
        if search > 0 { parts.append(String(format: String(localized: "crew.steps.search %lld", defaultValue: "searched %lld"), search)) }
        if run > 0 { parts.append(String(format: String(localized: "crew.steps.run %lld", defaultValue: "ran %lld"), run)) }
        if parts.isEmpty { return String(format: String(localized: "crew.steps.other %lld", defaultValue: "%lld steps"), steps.count) }
        return parts.joined(separator: " · ")
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "read": "doc.text"
        case "edit", "move": "pencil"
        case "delete": "trash"
        case "search": "magnifyingglass"
        case "fetch": "globe"
        case "execute": "terminal"
        case "think": "brain"
        default: "wrench.and.screwdriver"
        }
    }
}

private struct CrewTaskCard: View {
    let entry: CrewEntry
    let crew: Crew
    let runtime: CrewRuntime?
    @State private var open = false

    var body: some View {
        if let task = crew.tasks.first(where: { $0.id == entry.taskID }), let m = crew.member(task.memberID) ?? crew.member(entry.memberID) {
            let color = CrewLook.color(m, in: crew)
            VStack(alignment: .leading, spacing: 8) {
                Button { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } } label: {
                    HStack(spacing: 10) {
                        CrewFace(color: color, size: 22)
                        Text(m.name).font(.system(size: 13, weight: .semibold))
                        Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 14)
                        Text(task.text).font(.system(size: 12.5)).foregroundColor(HubTheme.body).lineLimit(open ? nil : 1)
                        Spacer(minLength: 8)
                        CrewTaskStatus(task: task)
                        if task.status == .running, runtime != nil {
                            Button(String(localized: "crew.stop", defaultValue: "Stop")) { runtime?.stop(m.id) }
                                .controlSize(.small)
                        }
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                            .foregroundColor(HubTheme.muted).rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if open {
                    let work = crew.memberLogs[m.id]?.first { $0.kind == .agent && $0.taskID == task.id }
                    if let steps = work?.steps, !steps.isEmpty { CrewSteps(steps: steps) }
                    let text = task.status == .running ? (work?.text ?? "") : task.result
                    if !text.isEmpty {
                        ChatMarkdownView(markdown: text).font(.system(size: 13)).textSelection(.enabled)
                    }
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(HubTheme.card))
            .overlay(alignment: .leading) {
                Rectangle().fill(color).frame(width: 3).clipShape(RoundedRectangle(cornerRadius: 2)).padding(.vertical, 8)
            }
            .padding(.leading, 38)
        }
    }
}

private struct CrewTaskStatus: View {
    let task: CrewTask
    var body: some View {
        HStack(spacing: 4) {
            switch task.status {
            case .running:
                ProgressView().controlSize(.mini)
                Text(String(localized: "crew.task.running", defaultValue: "Working")).foregroundColor(Color(hex: "#8AB4F8"))
            case .done:
                Image(systemName: "checkmark").foregroundColor(HubTheme.green)
                Text(String(localized: "crew.task.done", defaultValue: "Done")).foregroundColor(HubTheme.green)
                if let s = task.seconds { Text("\(s)s").foregroundColor(HubTheme.muted) }
            case .failed:
                Image(systemName: "exclamationmark.triangle").foregroundColor(HubTheme.red)
                Text(String(localized: "crew.task.failed", defaultValue: "Failed")).foregroundColor(HubTheme.red)
            case .stopped:
                Text(String(localized: "crew.task.stopped", defaultValue: "Stopped")).foregroundColor(HubTheme.secondary)
            }
        }
        .font(.system(size: 11.5, weight: .medium))
    }
}

private struct CrewPermissionView: View {
    let entry: CrewEntry
    let crew: Crew
    let runtime: CrewRuntime?

    var body: some View {
        if let card = entry.permission, let m = crew.member(entry.memberID) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    CrewFace(color: CrewLook.color(m, in: crew), size: 24)
                    Text(String(format: String(localized: "crew.permission.title %@ %@", defaultValue: "%@ wants to: %@"),
                                m.name, card.title.isEmpty ? card.kind : card.title))
                        .font(.system(size: 13.5, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let answer = card.answer {
                    Text(answerText(answer)).font(.system(size: 12)).foregroundColor(HubTheme.secondary)
                } else if runtime != nil {
                    HStack(spacing: 8) {
                        Button { runtime?.answer(entry.id, .allow) } label: {
                            Text(String(localized: "crew.permission.allow", defaultValue: "Allow"))
                                .font(.system(size: 12.5, weight: .semibold)).foregroundColor(HubTheme.onAccent)
                                .padding(.horizontal, 16).frame(height: 28)
                                .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.accent))
                        }
                        .buttonStyle(.plain)
                        Button(String(localized: "crew.permission.allow-crew", defaultValue: "Allow for this Crew")) {
                            runtime?.answer(entry.id, .allowForCrew)
                        }
                        Button(String(localized: "crew.permission.deny", defaultValue: "Don't")) { runtime?.answer(entry.id, .deny) }
                    }
                    .controlSize(.regular)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(HubTheme.accent.opacity(card.answer == nil ? 0.08 : 0.03)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HubTheme.accent.opacity(card.answer == nil ? 0.7 : 0.15)))
        }
    }

    private func answerText(_ answer: String) -> String {
        switch answer {
        case "allowed": String(localized: "crew.permission.allowed", defaultValue: "Allowed")
        case "allowedForCrew": String(localized: "crew.permission.allowed-crew", defaultValue: "Allowed for this Crew")
        case "denied": String(localized: "crew.permission.denied", defaultValue: "Not allowed")
        default: String(localized: "crew.permission.expired", defaultValue: "No longer waiting")
        }
    }
}

private struct CrewTaskBoard: View {
    let crew: Crew
    let runtime: CrewRuntime?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(String(localized: "crew.board", defaultValue: "Task board")).font(.system(size: 15, weight: .bold))
                Spacer()
                if runtime != nil, crew.tasks.contains(where: { $0.status == .running }) {
                    Button(String(localized: "crew.stop-all", defaultValue: "Stop everyone")) { runtime?.stopAll() }
                        .controlSize(.small)
                }
            }
            if crew.tasks.isEmpty && crew.notes.isEmpty {
                Text(String(localized: "crew.board.empty", defaultValue: "The tasks the lead hands out show here."))
                    .font(.system(size: 12)).foregroundColor(HubTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(spacing: 8) {
                    if !crew.notes.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(localized: "crew.board.notes", defaultValue: "Notes"))
                                .font(.system(size: 12, weight: .semibold)).foregroundColor(HubTheme.secondary)
                            ForEach(crew.notes.reversed()) { n in
                                HStack(alignment: .top, spacing: 8) {
                                    if let m = crew.member(n.memberID) {
                                        CrewFace(color: CrewLook.color(m, in: crew), size: 16)
                                    }
                                    Text(n.text).font(.system(size: 12)).foregroundColor(HubTheme.body)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: "#F7B32B").opacity(0.08)))
                    }
                    ForEach(crew.tasks.reversed()) { t in
                        if let m = crew.member(t.memberID) {
                            HStack(alignment: .top, spacing: 10) {
                                CrewFace(color: CrewLook.color(m, in: crew), size: 22)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(t.text).font(.system(size: 12.5, weight: .medium)).lineLimit(2)
                                    HStack(spacing: 4) {
                                        Text(m.name).font(.system(size: 11)).foregroundColor(HubTheme.secondary)
                                        CrewTaskStatus(task: t)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(HubTheme.card))
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.black.opacity(0.35)))
    }
}

/// One member's column (side by side): its own work.
private struct CrewColumn: View {
    let member: CrewMember
    let crew: Crew
    let color: Color
    let status: CrewMemberStatus
    let selected: Bool
    let runtime: CrewRuntime?
    let pick: () -> Void

    private var entries: [CrewEntry] {
        if member.isLead {
            return crew.entries.filter { ($0.kind == .user && $0.toMemberID == nil) || $0.memberID == member.id }
        }
        // Its own words and questions, and what you wrote to it; its tasks show as "From the lead".
        let direct = crew.entries.filter {
            ($0.kind == .user && $0.toMemberID == member.id) || ($0.kind != .task && $0.kind != .user && $0.memberID == member.id)
        }
        return (direct + (crew.memberLogs[member.id] ?? [])).sorted { $0.date < $1.date }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                CrewFace(color: color, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(member.name).font(.system(size: 15, weight: .bold))
                    Text(member.isLead ? String(localized: "crew.lead", defaultValue: "Lead") : member.role)
                        .font(.system(size: 11.5)).foregroundColor(HubTheme.secondary).lineLimit(1)
                }
                Spacer()
                CrewStatusDot(status: status)
            }
            .padding(12)
            .background(color.opacity(0.14))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(entries) { e in
                        if e.kind == .user && e.taskID != nil {
                            Text(String(format: String(localized: "crew.column.task %@", defaultValue: "From the lead: %@"), e.text))
                                .font(.system(size: 12)).foregroundColor(HubTheme.secondary)
                                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.field))
                        } else {
                            CrewEntryView(entry: e, crew: crew, runtime: runtime)
                        }
                    }
                }
                .padding(10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.black.opacity(0.35)))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(selected ? color.opacity(0.7) : Color.white.opacity(0.06), lineWidth: selected ? 1.5 : 1))
        .opacity(selected ? 1 : 0.85)
        .contentShape(Rectangle())
        .onTapGesture(perform: pick)
    }
}

// MARK: - A Crew in its own window

@MainActor
final class CrewWindows {
    static let shared = CrewWindows()
    private var windows: [UUID: NSWindow] = [:]

    func open(_ id: UUID) {
        if let w = windows[id] { w.makeKeyAndOrderFront(nil); NSApp.activate(); return }
        guard let crew = CrewStore.shared.crew(id) else { return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = crew.name
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(HubTheme.panel)
        window.minSize = NSSize(width: 760, height: 520)
        window.contentView = NSHostingView(rootView: CrewRoomContainer(id: id, popped: true)
            .preferredColorScheme(.dark).tint(HubTheme.accent))
        window.center()
        window.setFrameAutosaveName("crew-\(id.uuidString)")
        windows[id] = window
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.windows[id] = nil }
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func close(_ id: UUID) {
        windows.removeValue(forKey: id)?.close()
    }
}
