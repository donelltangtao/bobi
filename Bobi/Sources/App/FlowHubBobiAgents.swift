import AppKit
import SwiftUI

// The Bobis section: small agents that work from your memory (`brain bobi …`).
// Team: each Bobi, its schedule, its switch, Run now. Results: what they wrote, newest first.
// Phase 0: a Bobi reads (your recent conversations, new memories, open tasks) and writes a result;
// it can't act. Each one is a Markdown file in ~/BobiBrain/bobis/, readable and editable by hand.

/// The mail a mail Bobi answered (its text stays in Mail).
struct BrainBobiMailRef: Decodable, Equatable {
    let from: String
    let subject: String
    let date: String?
    let account: String?
    let mailbox: String?
    let messageId: Int?

    /// Enough of the message to open a reply to it in Mail.
    var message: MailMessage? {
        guard let account, let mailbox, let messageId else { return nil }
        return MailMessage(messageId: messageId, account: account, mailbox: mailbox, sender: from,
                           subject: subject, date: Date(), isRead: true)
    }
}

/// What a repo Bobi worked on: an issue, a pull request, a CI run.
struct BrainBobiItem: Decodable, Equatable {
    let type: String
    let number: Int?
    let title: String
    let url: String?
}

/// What a repo Bobi made and that waits for a click: open the draft PR, post the review, post the reply.
struct BrainBobiProposal: Decodable, Equatable {
    /// "pr", "review" or "issue-comment"
    let type: String
    let title: String?
    let pr: Int?
    let issue: Int?
}

struct BrainBobiRun: Decodable, Identifiable {
    let t: String
    let trigger: String
    let status: String
    let input: BrainBobiMailRef?
    let ms: Int
    let file: String?
    let error: String?
    var item: BrainBobiItem? = nil
    var proposal: BrainBobiProposal? = nil
    /// The Bobi Cloud run it mirrors, when the Cloud did it
    var cloud: String? = nil
    /// An autonomous Bobi did it on its own: posted (url), or tried and failed (error)
    var auto: BrainBobiAuto? = nil
    var usage: BrainBobiUsage? = nil
    var id: String { t + status }
}

struct BrainBobiAuto: Decodable {
    let state: String
    var url: String? = nil
    var error: String? = nil
}

struct BrainBobiWaiting: Decodable, Identifiable {
    let t: String
    let proposal: BrainBobiProposal
    let item: BrainBobiItem?
    var id: String { t }
}

struct BrainBobi: Decodable, Identifiable {
    let id: String
    let name: String
    /// "brief" (its schedule), "mail" (a mail that arrived), "repo" (works in a copy of a
    /// repository), "watch" (Prod Watch: checks addresses)
    let kind: String?
    /// The ready-made Bobi it was made from, if any
    var preset: String? = nil
    /// A repo Bobi's repository
    var repo: String? = nil
    /// What starts it: schedule, manual, issue-label, ci-failed, pr-opened, issue-opened, watch
    var on: String? = nil
    var label: String? = nil
    var urls: [String]? = nil
    /// Proposals waiting for a click, newest first
    var waiting: [BrainBobiWaiting]? = nil
    /// Runs in Bobi Cloud (Bobis › Cloud): the Mac no longer watches GitHub for it
    var cloud: Bool? = nil
    /// For a mail Bobi: "vip", "all", or words the sender or subject must contain
    let mail: String?
    let color: String
    let outfit: String
    let schedule: String
    let level: String
    let budget: Int
    let model: String
    let access: String
    let enabled: Bool
    let file: String
    let last: BrainBobiRun?
    let next: String?
    let runsToday: Int
    let running: Bool
    /// Today's runs, for the Day view (absent from a brain older than 0.10)
    var today: [BrainBobiTodayRun]? = nil
}

/// One of today's runs: when, how it went, what woke it up.
struct BrainBobiTodayRun: Decodable, Hashable {
    let t: String
    let status: String
    let trigger: String
}

/// What a run cost, at API rates.
struct BrainBobiUsage: Decodable {
    let costUsd: Double
}

/// `brain bobi show <id> --json`: a Bobi with its instructions, for the editor.
struct BrainBobiFull: Decodable {
    let id: String
    let name: String
    let kind: String?
    var on: String? = nil
    var repo: String? = nil
    var urls: [String]? = nil
    let mail: String?
    let instructions: String
    let color: String
    let outfit: String
    let schedule: String
    let budget: Int
    let access: String
    var level: String? = nil
    var tools: String? = nil
    var tone: String? = nil
    var length: String? = nil
    var lang: String? = nil
}

struct BrainBobiList: Decodable {
    let scheduler: Bool
    let bobis: [BrainBobi]
}

struct HubBobisTeamPage: View {
    @ObservedObject var router: HubRouter
    @State private var list: BrainBobiList?
    @State private var loading = true
    @State private var failed = false
    @State private var running: Set<String> = []
    @State private var notice: String?
    @State private var editing: BobiDraft?
    @State private var removing: BrainBobi?
    @State private var presets: [BrainBobiPreset] = []
    @State private var askingURLs: BrainBobiPreset?
    @State private var creating = false
    @State private var opened: BobiRef?
    @AppStorage("bobisTeamLayout") private var layoutRaw = BobiTeamLayout.tiles.rawValue
    /// Pinned Bobis (shown first) and the order set by hand: ids, comma-separated
    @AppStorage("bobisPinned") private var pinnedRaw = ""
    @AppStorage("bobisOrder") private var orderRaw = ""
    @State private var category = "all"
    @State private var query = ""


    private var pinned: [String] { pinnedRaw.split(separator: ",").map(String.init) }

    /// The Bobi whose sheet is open (its latest state is read from the list).
    struct BobiRef: Identifiable { let id: String }

    private var layout: Binding<BobiTeamLayout> {
        Binding(get: { BobiTeamLayout(rawValue: layoutRaw) ?? .tiles }, set: { layoutRaw = $0.rawValue })
    }

    var body: some View {
        HubPageScaffold(title: String(localized: "hub.page.bobis-team"),
                        subtitle: String(localized: "hub.bobis.subtitle")) {
            Button {
                creating = true
            } label: {
                Label(String(localized: "hub.bobis.new"), systemImage: "plus")
            }
            .buttonStyle(HubButtonStyle(primary: true))
        } content: {
            if loading {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
            } else if let list {
                if let notice {
                    Text(notice).font(.system(size: 12)).foregroundColor(HubTheme.body)
                }
                if !list.bobis.isEmpty {
                    BobiTeamBar(bobis: list.bobis, layout: layout)
                    HStack(spacing: 12) {
                        BobiCategoryPills(categories: BobiCategories.team(list.bobis), selection: $category)
                        if list.bobis.count > 3 { BobiSearchField(query: $query) }
                    }
                    let shown = BobiCategories.apply(ordered(list.bobis), category: category, query: query)
                    if shown.isEmpty {
                        Text(String(localized: "hub.bobis.filter-none"))
                            .font(.system(size: 12.5))
                            .foregroundColor(HubTheme.secondary)
                    }
                    team(shown)
                }
                if !presets.isEmpty {
                    BobiPresetGallery(presets: presets) { add($0) }
                        .padding(.top, 10)
                }
            } else {
                HubEmptyState(text: failed ? String(localized: "hub.bobis.error") : String(localized: "hub.bobis.empty"), state: .sleeping, color: "#22D3EE")
            }
        }
        .task { await load() }
        .sheet(item: $editing) { d in
            BobiEditor(draft: d) { editing = nil; Task { await load() } }
        }
        .sheet(isPresented: $creating) {
            BobiCreator { created in
                creating = false
                Task {
                    await load()
                    if let created { opened = BobiRef(id: created) }
                }
            }
        }
        .sheet(item: $opened) { ref in
            if let m = list?.bobis.first(where: { $0.id == ref.id }) {
                BobiSheet(bobi: m, busy: running.contains(m.id) || m.running,
                           run: { run(m) },
                           // another sheet or an alert can't open while this one is closing
                           edit: { opened = nil; Task { try? await Task.sleep(for: .milliseconds(350)); edit(m) } },
                           duplicate: { opened = nil; Task { try? await Task.sleep(for: .milliseconds(350)); duplicate(m) } },
                           setEnabled: { setEnabled(m, $0) },
                           remove: { opened = nil; Task { try? await Task.sleep(for: .milliseconds(350)); removing = m } },
                           close: { opened = nil })
            }
        }
        .sheet(item: $askingURLs) { p in
            BobiURLsSheet(preset: p) { urls in
                askingURLs = nil
                if let urls { add(p, urls: urls) }
            }
        }
        .alert(String(format: String(localized: "hub.bobis.remove-title"), removing?.name ?? ""),
               isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button(String(localized: "hub.bobis.remove"), role: .destructive) {
                if let m = removing {
                    Task {
                        _ = try? await BrainRunner.shared.run(["bobi", "remove", m.id, "--json"])
                        await load()
                    }
                }
                removing = nil
            }
            Button(String(localized: "hub.memory.settings.wipe.cancel"), role: .cancel) { removing = nil }
        } message: {
            Text(String(localized: "hub.bobis.remove-message"))
        }
    }

    /// The Bobis in the order set by hand (the others after, as brain lists them).
    private func ordered(_ bobis: [BrainBobi]) -> [BrainBobi] {
        let order = orderRaw.split(separator: ",").map(String.init)
        return bobis.enumerated().sorted { a, b in
            let ia = order.firstIndex(of: a.element.id) ?? Int.max, ib = order.firstIndex(of: b.element.id) ?? Int.max
            return ia == ib ? a.offset < b.offset : ia < ib
        }.map(\.element)
    }

    /// The Bobis, the pinned ones first, in the layout picked above them: no sections, the
    /// pills above pick a category.
    @ViewBuilder
    private func team(_ bobis: [BrainBobi]) -> some View {
        let pins = pinned
        let all = bobis.filter { pins.contains($0.id) } + bobis.filter { !pins.contains($0.id) }
        switch layout.wrappedValue {
        case .day:
            BobiDayView(bobis: all) { opened = BobiRef(id: $0.id) }
        case .list:
            ForEach(all) { m in
                bobiBlock(m).contextMenu { menu(m, in: all) }
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        case .tiles:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 12)], spacing: 12) {
                ForEach(all) { m in
                    BobiTile(bobi: m, busy: running.contains(m.id) || m.running,
                              open: { opened = BobiRef(id: m.id) },
                              setEnabled: { setEnabled(m, $0) })
                        .contextMenu { menu(m, in: all) }
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
        }
    }

    /// A Bobi's right-click: run, pin, move, edit, duplicate, remove.
    @ViewBuilder
    private func menu(_ m: BrainBobi, in group: [BrainBobi]) -> some View {
        if m.kind != "watch" {
            Button(String(localized: "hub.bobis.run-now")) { run(m) }
                .disabled(running.contains(m.id) || m.running || m.runsToday >= m.budget)
        }
        Button(pinned.contains(m.id) ? String(localized: "hub.bobis.unpin") : String(localized: "hub.bobis.pin")) { togglePin(m) }
        if group.count > 1 {
            Button(String(localized: "hub.bobis.move-up")) { move(m, by: -1, in: group) }
                .disabled(group.first?.id == m.id)
            Button(String(localized: "hub.bobis.move-down")) { move(m, by: 1, in: group) }
                .disabled(group.last?.id == m.id)
        }
        Divider()
        Button(String(localized: "hub.bobis.edit")) { edit(m) }
        Button(String(localized: "hub.bobis.duplicate")) { duplicate(m) }
        Button(String(localized: "hub.bobis.open-file")) { NSWorkspace.shared.open(URL(fileURLWithPath: m.file)) }
        Divider()
        Button(String(localized: "hub.bobis.remove"), role: .destructive) { removing = m }
    }

    private func togglePin(_ m: BrainBobi) {
        var pins = pinned
        if let i = pins.firstIndex(of: m.id) { pins.remove(at: i) } else { pins.append(m.id) }
        withAnimation(.easeOut(duration: 0.2)) { pinnedRaw = pins.joined(separator: ",") }
    }

    /// Swaps a Bobi with its neighbour in its group; the order is kept for the whole team.
    private func move(_ m: BrainBobi, by step: Int, in group: [BrainBobi]) {
        guard let i = group.firstIndex(where: { $0.id == m.id }), group.indices.contains(i + step),
              let all = list?.bobis else { return }
        var order = ordered(all).map(\.id)
        let other = group[i + step].id
        guard let a = order.firstIndex(of: m.id), let b = order.firstIndex(of: other) else { return }
        order.swapAt(a, b)
        withAnimation(.easeOut(duration: 0.2)) { orderRaw = order.joined(separator: ",") }
    }

    /// A copy of the Bobi, opened in the editor: saved as a new one on click.
    private func duplicate(_ m: BrainBobi) {
        Task {
            if let full = try? await BrainRunner.shared.run(["bobi", "show", m.id, "--json"], as: BrainBobiFull.self) {
                var d = BobiDraft(full)
                d.bobiId = nil
                d.name = String(format: String(localized: "hub.bobis.copy-name %@"), full.name)
                editing = d
            }
        }
    }

    private func edit(_ m: BrainBobi) {
        Task {
            if let full = try? await BrainRunner.shared.run(["bobi", "show", m.id, "--json"], as: BrainBobiFull.self) {
                editing = BobiDraft(full)
            }
        }
    }

    private func load() async {
        do {
            let l = try await BrainRunner.shared.run(["bobi", "list", "--json"], as: BrainBobiList.self)
            list = l
            failed = false
        } catch {
            failed = true
        }
        presets = (try? await BrainRunner.shared.run(["bobi", "presets", "--json"], as: [BrainBobiPreset].self)) ?? []
        loading = false
    }

    /// A ready-made Bobi: its repository (or the addresses it watches) first, then it's added, off.
    private func add(_ p: BrainBobiPreset, urls: String? = nil) {
        var args = ["bobi", "add", p.id, "--json"]
        if p.needsRepo {
            guard let repo = Self.pickRepository() else { return }
            args += ["--repo", repo]
        }
        if p.kind == "watch" {
            guard let urls else { askingURLs = p; return }
            args += ["--urls", urls]
        }
        notice = nil
        Task {
            struct Reply: Decodable { let id: String?; let error: String? }
            let r = try? await BrainRunner.shared.run(args, as: Reply.self)
            if let e = r?.error { notice = e }
            await load()
        }
    }

    /// The folder of a git repository, chosen in an open panel.
    static func pickRepository() -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = String(localized: "hub.bobis.pick-repo")
        panel.prompt = String(localized: "hub.bobis.pick-repo-button")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url.path
    }

    static func proposalText(_ w: BrainBobiWaiting) -> String {
        switch w.proposal.type {
        case "pr":     return String(format: String(localized: "hub.bobis.proposal-pr %@"), w.proposal.title ?? w.item?.title ?? "")
        case "review": return String(format: String(localized: "hub.bobis.proposal-review %lld"), w.proposal.pr ?? 0)
        default:       return String(format: String(localized: "hub.bobis.proposal-reply %lld"), w.proposal.issue ?? 0)
        }
    }

    static func applyLabel(_ type: String) -> String {
        switch type {
        case "pr":     return String(localized: "bobi.proposal.open-pr")
        case "review": return String(localized: "bobi.proposal.post-review")
        default:       return String(localized: "bobi.proposal.post-reply")
        }
    }

    /// What starts a Bobi, said in a tag.
    static func startText(_ m: BrainBobi) -> String {
        if m.kind == "mail" { return mailText(m.mail ?? "vip") }
        switch m.on {
        case "issue-label":
            let label = String(format: String(localized: "hub.bobis.on-issue-label %@"), m.label ?? "bobi")
            return m.schedule == "manual" ? label : label + " · " + scheduleText(m.schedule)
        case "ci-failed":    return String(localized: "hub.bobis.on-ci-failed")
        case "pr-opened":    return String(localized: "hub.bobis.on-pr-opened")
        case "issue-opened": return String(localized: "hub.bobis.on-issue-opened")
        case "watch":        return String(localized: "hub.bobis.on-watch")
        default:             return scheduleText(m.schedule)
        }
    }

    private func run(_ m: BrainBobi) {
        running.insert(m.id)
        notice = nil
        if m.kind == "mail" {
            // a mail Bobi answers the latest mail it listens to; its draft comes in the notch
            Task {
                switch await BobiCenter.shared.answerLatest(m) {
                case .answering(let message):
                    notice = String(format: String(localized: "hub.bobis.answering %@"), message.senderName)
                case .mailClosed:
                    notice = String(localized: "hub.bobis.mail-closed")
                case .noMail:
                    notice = String(localized: "hub.bobis.no-mail")
                }
                running.remove(m.id)
                await load()
            }
            return
        }
        Task {
            _ = try? await BrainRunner.shared.run(["bobi", "run", m.id, "--json"])
            running.remove(m.id)
            await load()
        }
    }

    private func setEnabled(_ m: BrainBobi, _ on: Bool) {
        Task {
            struct Reply: Decodable { let ok: Bool; let scheduler: Bool; let error: String? }
            if let r = try? await BrainRunner.shared.run(["bobi", "enable", m.id, on ? "on" : "off", "--json"], as: Reply.self),
               let e = r.error {
                notice = String(format: String(localized: "hub.bobis.scheduler-error"), e)
            }
            await load()
        }
    }

    // MARK: One Bobi: its card, its last result, its runs

    @ViewBuilder
    private func bobiBlock(_ m: BrainBobi) -> some View {
        let busy = running.contains(m.id) || m.running
        HubCard(padding: 20) {
            HStack(alignment: .top, spacing: 16) {
                HubLiveBobi(color: m.color, size: 52,
                             state: busy ? .working : (m.enabled ? .idle : .sleeping),
                             outfit: Outfit(rawValue: m.outfit) ?? .none, wearsOutfit: true)
                    .frame(width: 60)
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: m.name).font(.system(size: 16, weight: .bold))
                    HStack(spacing: 8) {
                        BobiTag(text: Self.startText(m), color: HubTheme.secondary)
                        if let repo = m.repo {
                            BobiTag(text: URL(fileURLWithPath: repo).lastPathComponent, color: Color(hex: m.color))
                        }
                        if m.kind == "watch" {
                            // Prod Watch asks nothing and has no budget: its addresses instead
                            ForEach(m.urls ?? [], id: \.self) { u in
                                BobiTag(text: URL(string: u)?.host ?? u, color: Color(hex: m.color))
                            }
                        } else {
                            BobiTag(text: Self.levelText(m.level), color: Color(hex: m.level == "autonome" ? "#C084FC" : "#34D399"))
                            BobiTag(text: String(format: String(localized: "hub.bobis.budget"), m.runsToday, m.budget), color: HubTheme.secondary)
                        }
                    }
                    Text(m.kind == "watch" && m.last == nil ? String(localized: "hub.bobis.urls-note") : statusLine(m, busy: busy))
                        .font(.system(size: 12))
                        .foregroundColor(m.last?.status == "error" && !busy ? Color(hex: "#FF6B6B") : HubTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                HStack(spacing: 10) {
                    if m.kind != "watch" {
                    Button {
                        run(m)
                    } label: {
                        HStack(spacing: 5) {
                            if busy { ProgressView().controlSize(.mini) } else { Image(systemName: "play.fill").font(.system(size: 9)) }
                            Text(busy ? String(localized: "hub.bobis.running") : String(localized: "hub.bobis.run-now"))
                        }
                    }
                    .buttonStyle(BobiSmallButtonStyle(tint: Color(hex: m.color)))
                    .disabled(busy || m.runsToday >= m.budget)
                    }
                    Toggle("", isOn: Binding(get: { m.enabled }, set: { setEnabled(m, $0) }))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .labelsHidden()
                        .help(m.enabled ? String(localized: "hub.bobis.turn-off") : String(localized: "hub.bobis.turn-on"))
                }
            }
            HubDivider()
            HStack(spacing: 14) {
                Button(String(localized: "hub.bobis.open-sheet")) { opened = BobiRef(id: m.id) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(HubTheme.text)
                if m.last?.file != nil {
                    Button(String(localized: "hub.bobis.see-results")) { router.page = .bobisResults }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(hex: "#A78BFA"))
                }
                Button(String(localized: "hub.bobis.edit")) { edit(m) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(HubTheme.text)
                Button(String(localized: "hub.bobis.open-file")) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: m.file))
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(hex: m.color))
                Text(m.kind == "watch" ? String(localized: "hub.bobis.watch-no-ai")
                     : m.access == "api" ? String(localized: "hub.bobis.access-api") : String(localized: "hub.bobis.access-subscription"))
                    .font(.system(size: 11.5))
                    .foregroundColor(HubTheme.muted)
                    .lineLimit(2)
                Spacer(minLength: 8)
                HubIconButton(symbol: "trash", help: String(localized: "hub.bobis.remove")) { removing = m }
            }
        }
    }

    private func statusLine(_ m: BrainBobi, busy: Bool) -> String {
        if busy { return String(localized: "hub.bobis.status-running") }
        var parts: [String] = []
        if let last = m.last {
            switch last.status {
            case "ok":    parts.append(String(format: String(localized: "hub.bobis.status-ok"), Self.when(last.t), Double(last.ms) / 1000))
            case "error": parts.append(String(format: String(localized: "hub.bobis.status-error"), last.error ?? ""))
            default:      parts.append(String(format: String(localized: "hub.bobis.status-skipped"), last.error ?? ""))
            }
        } else {
            parts.append(String(localized: "hub.bobis.status-never"))
        }
        if let next = m.next { parts.append(String(format: String(localized: "hub.bobis.status-next"), Self.when(next))) }
        // a mail Bobi listens only while Mail is open (Bobi never opens it)
        if m.kind == "mail", m.enabled,
           !NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == "com.apple.mail" }) {
            parts.append(String(localized: "hub.bobis.mail-closed"))
        }
        return parts.joined(separator: " · ")
    }

    static func when(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return iso }
        return d.formatted(.relative(presentation: .named))
    }

    static func scheduleText(_ s: String) -> String {
        let parts = s.split(separator: " ")
        if parts.count == 3, parts[0].lowercased() == "weekly",
           let dow = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"].firstIndex(of: parts[1].lowercased()) {
            return String(format: String(localized: "hub.bobis.schedule-weekly %@ %@"), Calendar.current.weekdaySymbols[dow], String(parts[2]))
        }
        guard parts.count == 2 else { return String(localized: "hub.bobis.schedule-manual") }
        let time = String(parts[1])
        switch parts[0].lowercased() {
        case "daily":    return String(format: String(localized: "hub.bobis.schedule-daily"), time)
        case "weekdays": return String(format: String(localized: "hub.bobis.schedule-weekdays"), time)
        default:         return String(localized: "hub.bobis.schedule-manual")
        }
    }

    static func mailText(_ filter: String) -> String {
        switch filter.lowercased() {
        case "vip":        return String(localized: "hub.bobis.mail-vip")
        case "all", "tous": return String(localized: "hub.bobis.mail-all")
        default:           return String(format: String(localized: "hub.bobis.mail-words %@"), filter)
        }
    }

    static func levelText(_ level: String) -> String {
        switch level {
        case "brouillon": return String(localized: "hub.bobis.level-draft")
        case "demander":  return String(localized: "hub.bobis.level-ask")
        case "autonome":  return String(localized: "hub.bobis.level-auto")
        default:          return String(localized: "hub.bobis.level-read")
        }
    }
}

/// Bobis › Results: everything the Bobis wrote, newest first. The newest is open; a click on
/// another opens it.
struct HubBobisResultsPage: View {
    struct Entry: Identifiable {
        let bobi: BrainBobi
        let run: BrainBobiRun
        var id: String { bobi.id + run.t }
    }

    @State private var entries: [Entry] = []
    @State private var loading = true
    @State private var open: String?
    @State private var notice: String?

    var body: some View {
        HubPageScaffold(title: String(localized: "hub.page.bobis-results"),
                        subtitle: String(localized: "hub.bobis.results-subtitle")) {
            if loading {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
            } else if entries.isEmpty {
                HubEmptyState(text: String(localized: "hub.bobis.results-empty"), state: .sleeping, color: "#A78BFA")
            } else {
                VStack(spacing: 12) {
                    if let notice {
                        Text(notice).font(.system(size: 12)).foregroundColor(HubTheme.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(entries) { e in entryCard(e) }
                }
            }
        }
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: BobiResultsFocus.changed)) { _ in
            Task { await load() }
        }
    }

    private func load() async {
        var out: [Entry] = []
        if let list = try? await BrainRunner.shared.run(["bobi", "list", "--json"], as: BrainBobiList.self) {
            for m in list.bobis {
                let runs = (try? await BrainRunner.shared.run(["bobi", "runs", m.id, "--json"], as: [BrainBobiRun].self)) ?? []
                out += runs.filter { $0.status == "ok" && $0.file != nil }.map { Entry(bobi: m, run: $0) }
            }
        }
        entries = out.sorted { $0.run.t > $1.run.t }
        if let f = BobiResultsFocus.file, let e = entries.first(where: { $0.run.file == f }) {
            open = e.id
            BobiResultsFocus.file = nil
        } else if open == nil {
            open = entries.first?.id
        }
        loading = false
    }

    @ViewBuilder
    private func entryCard(_ e: Entry) -> some View {
        let isOpen = open == e.id
        HubCard(padding: 18) {
            Button {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { open = isOpen ? nil : e.id }
            } label: {
                HStack(spacing: 12) {
                    HubLiveBobi(color: e.bobi.color, size: 30, state: .idle, outfit: Outfit(rawValue: e.bobi.outfit) ?? .none, wearsOutfit: true)
                        .frame(width: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            Text(verbatim: e.bobi.name).font(.system(size: 14, weight: .semibold)).foregroundColor(HubTheme.text)
                        }
                        Text((e.run.input.map { String(format: String(localized: "hub.bobis.reply-to %@ %@"), $0.from, $0.subject) + " · " } ?? "")
                             + HubBobisTeamPage.when(e.run.t))
                            .font(.system(size: 12)).foregroundColor(HubTheme.secondary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(HubTheme.muted)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // what it proposes waits here too, open or not: no need to go back to the team
            if let w = e.bobi.waiting?.first(where: { $0.t == e.run.t }) {
                BobiProposalRow(bobi: e.bobi, waiting: w) { error in
                    notice = error
                    Task { await load() }
                }
            } else if e.run.auto?.state == "applied", let p = e.run.proposal {
                BobiAutoRow(bobi: e.bobi, proposal: p, url: e.run.auto?.url)
            }
            if isOpen, let file = e.run.file, let text = try? String(contentsOfFile: file, encoding: .utf8) {
                HubDivider()
                BobiMarkdown(text: text)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                if let message = e.run.input?.message {
                    Button(String(localized: "bobi.card.open-draft")) {
                        MailController.shared.replyWithDraft(message, draft: text.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    .buttonStyle(HubButtonStyle(primary: true))
                }
            }
        }
    }
}

/// A repo Bobi's proposal waiting for the click: what it is, Discard, and the button that does it
/// (open the draft PR, post the review or the reply). On the team and on its result.
struct BobiProposalRow: View {
    let bobi: BrainBobi
    let waiting: BrainBobiWaiting
    /// Called when brain has answered: an error to show, or nil
    let done: (String?) -> Void
    @State private var acting = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: waiting.proposal.type == "pr" ? "arrow.triangle.pull" : "text.bubble")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(hex: bobi.color))
            Text(verbatim: HubBobisTeamPage.proposalText(waiting))
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 8)
            if acting {
                ProgressView().controlSize(.mini)
            } else {
                Button(String(localized: "bobi.proposal.discard")) { act(apply: false) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(HubTheme.secondary)
                Button(HubBobisTeamPage.applyLabel(waiting.proposal.type)) { act(apply: true) }
                    .buttonStyle(BobiSmallButtonStyle(tint: Color(hex: bobi.color)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(hex: bobi.color).opacity(0.1)))
    }

    /// The click: open the draft PR, post the review or the reply — or drop it.
    private func act(apply: Bool) {
        acting = true
        let (id, t) = (bobi.id, waiting.t)
        Task {
            struct Reply: Decodable { let state: String; let url: String?; let error: String? }
            let r = try? await BrainRunner.shared.run(["bobi", apply ? "apply" : "discard", id, t, "--json"], as: Reply.self)
            if apply, r?.state == "applied", let url = r?.url.flatMap(URL.init(string:)) { NSWorkspace.shared.open(url) }
            let failed = r?.state == "failed" || r == nil
            acting = false
            done(failed ? String(format: String(localized: "bobi.proposal.failed %@"), r?.error ?? String(localized: "hub.bobis.error")) : nil)
        }
    }
}

/// What an autonomous Bobi did on its own: said, with a link to it on GitHub. Nothing to click.
struct BobiAutoRow: View {
    let bobi: BrainBobi
    let proposal: BrainBobiProposal
    let url: String?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(hex: bobi.color))
            Text(verbatim: Self.text(proposal))
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 8)
            if let u = url.flatMap(URL.init(string:)) {
                Button(String(localized: "hub.bobis.auto-open")) { NSWorkspace.shared.open(u) }
                    .buttonStyle(BobiSmallButtonStyle(tint: Color(hex: bobi.color)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(hex: bobi.color).opacity(0.1)))
    }

    static func text(_ p: BrainBobiProposal) -> String {
        switch p.type {
        case "pr":     return String(format: String(localized: "hub.bobis.auto-pr %@"), p.title ?? "")
        case "review": return String(format: String(localized: "hub.bobis.auto-review %lld"), p.pr ?? 0)
        default:       return String(format: String(localized: "hub.bobis.auto-reply %lld"), p.issue ?? 0)
        }
    }
}

/// The result the notch's Read asked for: the Results page opens it.
@MainActor
enum BobiResultsFocus {
    static var file: String?
    static let changed = Notification.Name("BobiBobiResultsFocus")

    static func show(_ file: String?) {
        self.file = file
        FlowHubController.shared.show(.bobisResults)
        NotificationCenter.default.post(name: changed, object: nil)
    }
}

// MARK: - Ready-made Bobis

/// `brain bobi presets --json`: one ready-made Bobi of the gallery.
struct BrainBobiPreset: Decodable, Identifiable {
    let id: String
    let name: String
    let pitch: String
    let color: String
    let outfit: String
    /// "brief", "repo" or "watch"
    let kind: String
    let needsRepo: Bool
    /// The Bobi made from it, once added
    let added: String?
    /// What wakes it up, and when (its job line in the gallery)
    var on: String? = nil
    var schedule: String? = nil
}

/// Hire, under the team: the ready-made Bobis, like job offers. Pills pick a category.
struct BobiPresetGallery: View {
    let presets: [BrainBobiPreset]
    let add: (BrainBobiPreset) -> Void
    @State private var category = "all"

    private var categories: [BobiCategory] {
        var out = [BobiCategory(id: "all", title: String(localized: "hub.bobis.filter-all"), symbol: "square.grid.2x2", count: presets.count)]
        for w in BobiWake.allCases {
            let n = presets.filter { Self.wake($0) == w }.count
            if n > 0 { out.append(BobiCategory(id: w.rawValue, title: w.title, symbol: w.symbol, count: n)) }
        }
        return out
    }

    var body: some View {
        let shown = category == "all" ? presets : presets.filter { Self.wake($0).rawValue == category }
        VStack(alignment: .leading, spacing: 12) {
            HubLabel(String(localized: "hub.bobis.recruit-title"))
            Text(String(localized: "hub.bobis.presets-subtitle"))
                .font(.system(size: 12.5))
                .foregroundColor(HubTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            BobiCategoryPills(categories: categories, selection: $category)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12)], spacing: 12) {
                ForEach(shown) { p in
                    card(p).transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
        }
    }

    static func wake(_ p: BrainBobiPreset) -> BobiWake {
        if p.kind == "watch" || p.on == "watch" { return .watch }
        if BobiWake.githubTriggers.contains(p.on ?? "") { return .github }
        if let s = p.schedule, s != "manual" { return .schedule }
        return .manual
    }

    /// When it works, said like a job offer.
    static func hours(_ p: BrainBobiPreset) -> String {
        switch wake(p) {
        case .github: return BobiEditor.startText(p.on ?? "")
        case .watch:  return String(localized: "hub.bobis.tile-watching")
        case .schedule: return HubBobisTeamPage.scheduleText(p.schedule ?? "manual")
        default:      return String(localized: "hub.bobis.tile-manual")
        }
    }

    private func card(_ p: BrainBobiPreset) -> some View {
        HubCard(padding: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    HubLiveBobi(color: p.color, size: 46, state: .idle,
                                 outfit: Outfit(rawValue: p.outfit) ?? .none, wearsOutfit: true)
                        .frame(width: 54, height: 52)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(String(format: String(localized: "hub.bobis.recruit-wanted %@"), p.name))
                            .font(.system(size: 14, weight: .bold))
                            .lineLimit(1)
                        Text(verbatim: p.pitch)
                            .font(.system(size: 12))
                            .foregroundColor(HubTheme.secondary)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 5) {
                            Image(systemName: "clock").font(.system(size: 10, weight: .semibold))
                            Text(String(format: String(localized: "hub.bobis.recruit-hours %@"), Self.hours(p)))
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundColor(Color(hex: p.color))
                        .padding(.top, 2)
                    }
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 8)
                HStack {
                    Spacer()
                    if p.added != nil {
                        Label(String(localized: "hub.bobis.recruit-hired"), systemImage: "checkmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(HubTheme.muted)
                    } else {
                        Button {
                            add(p)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                                Text(String(localized: "hub.bobis.recruit"))
                            }
                        }
                        .buttonStyle(BobiSmallButtonStyle(tint: Color(hex: p.color)))
                    }
                }
            }
            // every card the same height, whatever its text
            .frame(height: 150, alignment: .top)
        }
    }
}

/// Prod Watch's addresses, asked for before it is added.
struct BobiURLsSheet: View {
    let preset: BrainBobiPreset
    let done: (String?) -> Void
    @State private var urls = ""

    private var valid: Bool {
        urls.split(whereSeparator: { $0 == "," || $0.isWhitespace })
            .contains { $0.hasPrefix("https://") || $0.hasPrefix("http://") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                HubLiveBobi(color: preset.color, size: 44, state: .idle,
                             outfit: Outfit(rawValue: preset.outfit) ?? .none, wearsOutfit: true)
                    .frame(width: 52, height: 50)
                Text(String(localized: "hub.bobis.urls-title"))
                    .font(.system(size: 15, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HubField(placeholder: String(localized: "hub.bobis.urls-placeholder"), text: $urls) {
                if valid { done(urls) }
            }
            Text(String(localized: "hub.bobis.urls-note"))
                .font(.system(size: 11.5))
                .foregroundColor(HubTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(String(localized: "hub.memory.settings.wipe.cancel")) { done(nil) }
                    .buttonStyle(HubButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "hub.bobis.preset-add")) { done(urls) }
                    .buttonStyle(HubButtonStyle(primary: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!valid)
            }
        }
        .padding(24)
        .frame(width: 460)
        .background(HubTheme.panel)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Creating and editing a Bobi

/// What `brain bobi from-pattern <id> --json` prints.
struct BrainBobiFromPattern: Decodable {
    let name: String
    let instructions: String
    let schedule: String
    let color: String
    let outfit: String
}

struct BobiDraft: Identifiable {
    enum When: String, CaseIterable { case manual, daily, weekdays, weekly, mail }
    enum MailFilter: String, CaseIterable { case vip, all, words }
    let id = UUID()
    var bobiId: String?
    var name = ""
    var instructions = ""
    var when: When = .daily
    var time = Calendar.current.date(bySettingHour: 8, minute: 30, second: 0, of: Date()) ?? Date()
    var color = "#22D3EE"
    var outfit = "none"
    var budget = 3
    var access = "subscription"
    var mailFilter: MailFilter = .vip
    var mailWords = ""
    /// Weekly: the day, as Calendar counts it (1 = Sunday)
    var weekday = 2
    /// A ready-made Bobi's kind ("repo", "watch"), kept as it is; nil for brief and mail Bobis
    var kind: String?
    /// What starts it (issue-label, ci-failed, pr-opened, issue-opened, watch…), kept as it is
    var on: String?
    var repo: String?
    var urls = ""
    /// A repo Bobi: "demander" (asks first) or "autonome" (does it on its own)
    var level = "demander"
    /// A repo Bobi: "read" or "write", kept as it is
    var tools: String?
    /// How it writes: "dry", "fun", "warm" or plain; "short", "long" or normal; a language or Bobi's
    var tone = ""
    var length = ""
    var lang = ""

    private static let days = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

    init() {}

    /// A new Bobi written from a pattern (`brain bobi from-pattern`): reviewed in the editor, saved on click.
    init(fromPattern p: BrainBobiFromPattern) {
        name = p.name; instructions = p.instructions; color = p.color; outfit = p.outfit
        let parts = p.schedule.split(separator: " ")
        if parts.count == 2, let w = When(rawValue: String(parts[0])) {
            when = w
            let hm = parts[1].split(separator: ":").compactMap { Int($0) }
            if hm.count == 2 { time = Calendar.current.date(bySettingHour: hm[0], minute: hm[1], second: 0, of: Date()) ?? time }
        } else {
            when = .manual
        }
    }

    init(_ m: BrainBobiFull) {
        bobiId = m.id; name = m.name; instructions = m.instructions
        color = m.color; outfit = m.outfit; budget = m.budget; access = m.access
        if m.kind == "repo" || m.kind == "watch" { kind = m.kind }
        on = m.on; repo = m.repo; urls = (m.urls ?? []).joined(separator: ", ")
        level = m.level == "autonome" ? "autonome" : "demander"
        tools = m.tools
        tone = m.tone ?? ""; length = m.length ?? ""; lang = m.lang ?? ""
        if m.kind == "mail" {
            when = .mail
            switch (m.mail ?? "vip").lowercased() {
            case "vip": mailFilter = .vip
            case "all", "tous": mailFilter = .all
            default: mailFilter = .words; mailWords = m.mail ?? ""
            }
            return
        }
        let parts = m.schedule.split(separator: " ")
        if parts.count == 3, parts[0] == "weekly", let d = Self.days.firstIndex(of: String(parts[1])) {
            when = .weekly
            weekday = d + 1
            let hm = parts[2].split(separator: ":").compactMap { Int($0) }
            if hm.count == 2 { time = Calendar.current.date(bySettingHour: hm[0], minute: hm[1], second: 0, of: Date()) ?? time }
        } else if parts.count == 2, let w = When(rawValue: String(parts[0])) {
            when = w
            let hm = parts[1].split(separator: ":").compactMap { Int($0) }
            if hm.count == 2 { time = Calendar.current.date(bySettingHour: hm[0], minute: hm[1], second: 0, of: Date()) ?? time }
        } else {
            when = .manual
        }
    }

    var schedule: String {
        guard when != .manual, when != .mail else { return "manual" }
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        if when == .weekly {
            return String(format: "weekly %@ %02d:%02d", Self.days[max(0, min(6, weekday - 1))], c.hour ?? 8, c.minute ?? 30)
        }
        return String(format: "%@ %02d:%02d", when.rawValue, c.hour ?? 8, c.minute ?? 30)
    }

    /// A GitHub Bobi starts on GitHub, not on a schedule (Night Shift: on issues, at night).
    var startsOnGitHub: Bool { ["issue-label", "ci-failed", "pr-opened", "issue-opened"].contains(on ?? "") }

    var json: [String: Any] {
        var d: [String: Any] = ["name": name, "instructions": instructions, "schedule": schedule,
                                "color": color, "outfit": outfit, "budget": budget, "access": access,
                                "kind": kind ?? (when == .mail ? "mail" : "brief")]
        if let repo { d["repo"] = repo }
        if kind == "repo" { d["level"] = level }
        // a copy keeps what wakes it and what it may do (an edit keeps them anyway)
        if let on { d["on"] = on }
        if kind == "repo", let tools { d["tools"] = tools }
        d["tone"] = tone; d["length"] = length; d["lang"] = lang
        if kind == "watch" { d["urls"] = urls }
        if when == .mail {
            d["mail"] = mailFilter == .words ? mailWords.trimmingCharacters(in: .whitespaces) : mailFilter.rawValue
        }
        if let bobiId { d["id"] = bobiId }
        return d
    }
}

struct BobiEditor: View {
    @State var draft: BobiDraft
    let done: () -> Void
    /// Called once the Bobi is saved (before done)
    var saved: (() -> Void)? = nil
    @State private var saving = false
    @State private var error: String?
    @State private var confirmRemove = false

    static let colors = [
        "#FF453A", "#FF6B6B", "#FB7185", "#F472B6", "#E879F9", "#C084FC", "#A78BFA", "#7C5CFF", "#6366F1", "#3B9EFF", "#38BDF8", "#22D3EE",
        "#2DD4BF", "#10B981", "#34D399", "#A3E635", "#FACC15", "#F7B32B", "#FB923C", "#F97316", "#E07950", "#D6B98C", "#8E939C", "#F5F6F8"
    ]

    /// The colour well's value, kept as the draft's hex.
    private var customColor: Binding<Color> {
        Binding(get: { Color(hex: draft.color) }, set: { draft.color = Self.hex($0) })
    }

    private static func hex(_ color: Color) -> String {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return "#F5F6F8" }
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }

    var body: some View {
        VStack(spacing: 0) {
            // the Bobi, as it will look, and its name
            HStack(spacing: 16) {
                HubLiveBobi(color: draft.color, size: 54, state: .idle, outfit: Outfit(rawValue: draft.outfit) ?? .none, wearsOutfit: true)
                    .frame(width: 70, height: 56)
                    .background(Circle().fill(Color.white.opacity(0.06)).frame(width: 74, height: 74))
                VStack(alignment: .leading, spacing: 4) {
                    Text(draft.bobiId == nil ? String(localized: "hub.bobis.new") : String(localized: "hub.bobis.edit-title"))
                        .font(.system(size: 11.5, weight: .bold))
                        .tracking(1)
                        .foregroundColor(HubTheme.muted)
                    TextField(String(localized: "hub.bobis.field-name-placeholder"), text: $draft.name)
                        .textFieldStyle(.plain)
                        .font(.system(size: 20, weight: .bold))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .padding(.top, 22)
            .padding(.bottom, 16)
            HubDivider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if draft.kind == "repo" || draft.repo != nil {
                        field(String(localized: "hub.bobis.field-repo")) {
                            HStack(spacing: 10) {
                                Text(verbatim: draft.repo ?? "—")
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .foregroundColor(HubTheme.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.head)
                                Spacer(minLength: 8)
                                Button(String(localized: "hub.bobis.change")) {
                                    if let r = HubBobisTeamPage.pickRepository() { draft.repo = r }
                                }
                                .buttonStyle(HubButtonStyle())
                            }
                        }
                    }
                    if draft.kind == "watch" {
                        field(String(localized: "hub.bobis.field-urls")) {
                            HubField(placeholder: String(localized: "hub.bobis.urls-placeholder"), text: $draft.urls)
                            Text(String(localized: "hub.bobis.urls-note"))
                                .font(.system(size: 11.5))
                                .foregroundColor(HubTheme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                    field(String(localized: "hub.bobis.field-when")) {
                        if draft.startsOnGitHub {
                            Text(verbatim: BobiEditor.startText(draft.on ?? ""))
                                .font(.system(size: 13, weight: .medium))
                        }
                        if draft.on != "ci-failed" && draft.on != "pr-opened" && draft.on != "issue-opened" {
                        Picker("", selection: $draft.when) {
                            Text(String(localized: "hub.bobis.schedule-manual")).tag(BobiDraft.When.manual)
                            Text(String(localized: "hub.bobis.when-daily")).tag(BobiDraft.When.daily)
                            Text(String(localized: "hub.bobis.when-weekdays")).tag(BobiDraft.When.weekdays)
                            Text(String(localized: "hub.bobis.when-weekly")).tag(BobiDraft.When.weekly)
                            if draft.kind == nil {
                                Text(String(localized: "hub.bobis.when-mail")).tag(BobiDraft.When.mail)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        }
                        if draft.when == .daily || draft.when == .weekdays || draft.when == .weekly {
                            HStack(spacing: 8) {
                                if draft.when == .weekly {
                                    Picker("", selection: $draft.weekday) {
                                        ForEach(1...7, id: \.self) { d in
                                            Text(Calendar.current.weekdaySymbols[d - 1]).tag(d)
                                        }
                                    }
                                    .labelsHidden()
                                    .fixedSize()
                                }
                                Text(String(localized: "hub.bobis.at")).font(.system(size: 12.5)).foregroundColor(HubTheme.secondary)
                                DatePicker("", selection: $draft.time, displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                                    .fixedSize()
                            }
                        }
                        if draft.when == .mail {
                            HStack(spacing: 10) {
                                Picker("", selection: $draft.mailFilter) {
                                    Text(String(localized: "hub.bobis.mail-vip")).tag(BobiDraft.MailFilter.vip)
                                    Text(String(localized: "hub.bobis.mail-all")).tag(BobiDraft.MailFilter.all)
                                    Text(String(localized: "hub.bobis.mail-containing")).tag(BobiDraft.MailFilter.words)
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .fixedSize()
                                if draft.mailFilter == .words {
                                    HubField(placeholder: String(localized: "hub.bobis.mail-words-placeholder"), text: $draft.mailWords)
                                }
                            }
                            Text(String(localized: "hub.bobis.mail-note"))
                                .font(.system(size: 11.5))
                                .foregroundColor(HubTheme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    }
                    if draft.kind == "repo" {
                        field(String(localized: "hub.bobis.field-level")) {
                            Picker("", selection: $draft.level) {
                                Text(String(localized: "hub.bobis.level-ask")).tag("demander")
                                Text(String(localized: "hub.bobis.level-auto")).tag("autonome")
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .fixedSize()
                            Text(draft.level == "autonome" ? String(localized: "hub.bobis.level-auto-note") : String(localized: "hub.bobis.level-ask-note"))
                                .font(.system(size: 11.5))
                                .foregroundColor(HubTheme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    field(String(localized: "hub.bobis.field-instructions")) {
                        ZStack(alignment: .topLeading) {
                            if draft.instructions.isEmpty {
                                Text(draft.when == .mail ? String(localized: "hub.bobis.field-instructions-mail")
                                                         : String(localized: "hub.bobis.field-instructions-placeholder"))
                                    .font(.system(size: 13))
                                    .foregroundColor(HubTheme.muted)
                                    .padding(.horizontal, 12).padding(.vertical, 9)
                                    .allowsHitTesting(false)
                            }
                            TextEditor(text: $draft.instructions)
                                .font(.system(size: 13))
                                .scrollContentBackground(.hidden)
                                .padding(.horizontal, 7).padding(.vertical, 6)
                        }
                        .frame(height: 170)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(HubTheme.field))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
                    }
                    field(String(localized: "hub.bobis.field-look")) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .top, spacing: 14) {
                                Text(String(localized: "hub.bobis.look-color"))
                                    .font(.system(size: 12.5)).foregroundColor(HubTheme.secondary)
                                    .frame(width: 64, alignment: .leading)
                                    .padding(.top, 2)
                                LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 8), count: 12),
                                          alignment: .leading, spacing: 8) {
                                    ForEach(Self.colors, id: \.self) { c in
                                        Button { draft.color = c } label: {
                                            Circle().fill(Color(hex: c)).frame(width: 20, height: 20)
                                                .overlay(Circle().strokeBorder(Color.white, lineWidth: 2).padding(-3)
                                                    .opacity(draft.color.uppercased() == c ? 1 : 0))
                                                .frame(width: 22, height: 22)
                                                .contentShape(Circle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .fixedSize()
                                VStack(spacing: 4) {
                                    ColorPicker("", selection: customColor, supportsOpacity: false)
                                        .labelsHidden()
                                    Text(String(localized: "hub.bobis.look-custom"))
                                        .font(.system(size: 10.5)).foregroundColor(HubTheme.muted)
                                }
                                Spacer(minLength: 0)
                            }
                            HStack(spacing: 14) {
                                Text(String(localized: "hub.bobis.look-outfit"))
                                    .font(.system(size: 12.5)).foregroundColor(HubTheme.secondary)
                                    .frame(width: 64, alignment: .leading)
                                Picker("", selection: $draft.outfit) {
                                    ForEach(Outfit.allCases.filter { $0 != .auto }, id: \.rawValue) { o in
                                        Text(o.displayName).tag(o.rawValue)
                                    }
                                }
                                .labelsHidden()
                                .fixedSize()
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    if draft.kind != "watch" {
                        field(String(localized: "hub.bobis.personality")) {
                            BobiPersonalityFields(tone: $draft.tone, length: $draft.length, lang: $draft.lang)
                        }
                    }
                    HStack(alignment: .top, spacing: 24) {
                        field(String(localized: "hub.bobis.field-budget")) {
                            Stepper(String(format: String(localized: "hub.bobis.budget-per-day"), draft.budget),
                                    value: $draft.budget, in: 1...20)
                                .font(.system(size: 13))
                        }
                        field(String(localized: "hub.bobis.field-access")) {
                            Picker("", selection: $draft.access) {
                                Text(String(localized: "hub.bobis.access-sub-short")).tag("subscription")
                                Text(String(localized: "hub.bobis.access-api-short")).tag("api")
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                    if let error {
                        Text(error).font(.system(size: 12)).foregroundColor(Color(hex: "#FF6B6B"))
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 520)
            HubDivider()
            HStack(spacing: 10) {
                if draft.bobiId != nil {
                    Button { confirmRemove = true } label: {
                        Label(String(localized: "hub.bobis.remove"), systemImage: "trash")
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(HubTheme.red)
                }
                Spacer()
                Button(String(localized: "hub.memory.settings.wipe.cancel")) { done() }
                    .buttonStyle(HubButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button {
                    save()
                } label: {
                    HStack(spacing: 6) {
                        if saving { ProgressView().controlSize(.small) }
                        Text(String(localized: "hub.bobis.save"))
                    }
                }
                .buttonStyle(HubButtonStyle(primary: true))
                .keyboardShortcut(.defaultAction)
                .disabled(saving || draft.name.trimmingCharacters(in: .whitespaces).isEmpty
                          || (draft.when != .mail && draft.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                          || (draft.when == .mail && draft.mailFilter == .words && draft.mailWords.trimmingCharacters(in: .whitespaces).isEmpty))
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .frame(width: 620)
        .background(HubTheme.panel)
        .preferredColorScheme(.dark)
        .alert(String(format: String(localized: "hub.bobis.remove-title"), draft.name), isPresented: $confirmRemove) {
            Button(String(localized: "hub.bobis.remove"), role: .destructive) { remove() }
            Button(String(localized: "hub.memory.settings.wipe.cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "hub.bobis.remove-message"))
        }
    }

    /// What starts a GitHub Bobi, for the editor.
    static func startText(_ on: String) -> String {
        switch on {
        case "issue-label":  return String(format: String(localized: "hub.bobis.on-issue-label %@"), "bobi")
        case "ci-failed":    return String(localized: "hub.bobis.on-ci-failed")
        case "pr-opened":    return String(localized: "hub.bobis.on-pr-opened")
        default:             return String(localized: "hub.bobis.on-issue-opened")
        }
    }

    private func field<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HubLabel(label)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func save() {
        guard let data = try? JSONSerialization.data(withJSONObject: draft.json) else { return }
        saving = true
        error = nil
        Task {
            struct Reply: Decodable { let id: String?; let error: String? }
            let r = try? await BrainRunner.shared.run(["bobi", "save", "--json", "--data", data.base64EncodedString()], as: Reply.self)
            saving = false
            if let e = r?.error { error = e; return }
            if r?.id == nil { error = String(localized: "hub.bobis.error"); return }
            saved?()
            done()
        }
    }

    private func remove() {
        guard let id = draft.bobiId else { return }
        Task {
            _ = try? await BrainRunner.shared.run(["bobi", "remove", id, "--json"])
            done()
        }
    }
}

/// A small capsule button in the Bobi's colour (Run now on its card).
struct BobiSmallButtonStyle: ButtonStyle {
    let tint: Color
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(enabled ? tint : HubTheme.muted)
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(Capsule().fill((enabled ? tint : HubTheme.muted).opacity(configuration.isPressed ? 0.26 : 0.16)))
            .overlay(Capsule().strokeBorder((enabled ? tint : HubTheme.muted).opacity(0.35)))
            .contentShape(Capsule())
    }
}

struct BobiTag: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.12)))
            .lineLimit(1)
    }
}

/// The result, as Markdown: "## " titles, "- " bullets, paragraphs, **bold** and links inline.
struct BobiMarkdown: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                switch b.kind {
                case .title:
                    Text(inline(b.text)).font(.system(size: 14, weight: .bold)).padding(.top, 6)
                case .bullet:
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: "•").foregroundColor(HubTheme.muted)
                        Text(inline(b.text)).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 13))
                    .foregroundColor(HubTheme.body)
                case .paragraph:
                    Text(inline(b.text)).font(.system(size: 13)).foregroundColor(HubTheme.body)
                        .fixedSize(horizontal: false, vertical: true)
                case .quote:
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 1.5).fill(Color(hex: "#A78BFA").opacity(0.7)).frame(width: 3)
                        Text(inline(b.text)).font(.system(size: 13)).italic().foregroundColor(HubTheme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                case .rule:
                    HubDivider().padding(.vertical, 4)
                case .code:
                    // a fenced block (a repo Bobi quotes code): as it is, in mono, scrolling sideways
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(verbatim: b.text)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(HubTheme.body)
                            .fixedSize(horizontal: true, vertical: true)
                            .padding(10)
                    }
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.05)))
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    enum Kind { case title, bullet, paragraph, quote, rule, code }
    struct Block { let kind: Kind; let text: String }

    private var blocks: [Block] {
        var out: [Block] = []
        var fence: [String]? = nil
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let f = fence { out.append(Block(kind: .code, text: f.joined(separator: "\n"))); fence = nil }
                else { fence = [] }
                continue
            }
            if fence != nil { fence!.append(String(raw)); continue }
            if let b = Self.block(line) { out.append(b) }
        }
        if let f = fence, !f.isEmpty { out.append(Block(kind: .code, text: f.joined(separator: "\n"))) }
        return out
    }

    private static func block(_ line: String) -> Block? {
        if line.isEmpty { return nil }
        if line.allSatisfy({ $0 == "-" || $0 == "*" || $0 == "_" }) && line.count >= 3 { return Block(kind: .rule, text: "") }
        if line.hasPrefix(">") { return Block(kind: .quote, text: line.dropFirst().trimmingCharacters(in: .whitespaces)) }
        if line.hasPrefix("#") { return Block(kind: .title, text: line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)) }
        if line.hasPrefix("- ") || line.hasPrefix("* ") { return Block(kind: .bullet, text: String(line.dropFirst(2))) }
        if let r = line.range(of: #"^\d+\. "#, options: .regularExpression) { return Block(kind: .bullet, text: String(line[r.upperBound...])) }
        return Block(kind: .paragraph, text: line)
    }

    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}
