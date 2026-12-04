import AppKit
import Combine
import EventKit
import Foundation

/// Today and Calendar: the Mac's own calendars and Reminders (iCloud, Google, Exchange…
/// whatever Calendar.app and Reminders.app show), read and written with EventKit on this Mac.
/// Nothing goes over the network; to-dos added here sync to the iPhone through Reminders.
///
/// Two header tabs show it (TodayView, CalendarMonthView). Before a meeting the island opens
/// onto Today by itself, and the compact island counts down the last hour.
///
/// Like Bobidoro, nothing ticks while the island is hidden: one timer waits for the next
/// reminder, start or end (CalendarEngine.nextWake), and EventKit's change notification
/// reloads the day when an event or a reminder is added or moved.
@MainActor
final class CalendarController: ObservableObject {
    static let shared = CalendarController()

    enum Access: Equatable { case unknown, granted, denied }

    @Published private(set) var access: Access = .unknown
    @Published private(set) var todoAccess: Access = .unknown
    /// Today's and tomorrow's events (tomorrow so a late-evening countdown crosses midnight).
    @Published private(set) var items: [CalendarItem] = []
    /// Open reminders due by today (or undated), and the ones ticked off today.
    @Published private(set) var todos: [TodoItem] = []
    /// The reminder just raised: Today shows that meeting first for a while.
    @Published private(set) var notice: CalendarReminder?
    @Published private(set) var noticeUntil: Date?

    private let store = EKEventStore()
    private var timer: Timer?
    private var lastCheck = Date()
    private var observers: [NSObjectProtocol] = []

    // MARK: Settings

    static let enabledKey = "calendarRemindersEnabled"
    static let leadsKey = "calendarReminderLeads"
    static let defaultLeads = [10, 1]
    static let leadChoices = [0, 1, 5, 10, 15, 30]

    /// Pop-up reminders and the compact countdown. The tabs work either way.
    static var remindersEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    static func setRemindersEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: enabledKey)
        shared.scheduleNext()
        shared.objectWillChange.send()
    }

    static var leads: [Int] {
        let stored = UserDefaults.standard.array(forKey: leadsKey) as? [Int]
        return CalendarEngine.sanitize(leads: stored ?? defaultLeads)
    }

    static func setLeads(_ leads: [Int]) {
        UserDefaults.standard.set(CalendarEngine.sanitize(leads: leads), forKey: leadsKey)
        shared.scheduleNext()
    }

    private init() {}

    /// Reads what macOS already allows. Never asks at launch: the first visit to Today or
    /// Calendar asks (requestAccess), so a new user is not greeted by two system prompts.
    func start() {
        readAccess()
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
                MainActor.assumeIsolated { CalendarController.shared.reload() }
            })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { CalendarController.shared.reload() }
            })
        reload()
    }

    // MARK: Access

    private func readAccess() {
        access = Self.access(EKEventStore.authorizationStatus(for: .event))
        todoAccess = Self.access(EKEventStore.authorizationStatus(for: .reminder))
    }

    private static func access(_ status: EKAuthorizationStatus) -> Access {
        switch status {
        case .fullAccess, .authorized: return .granted
        case .denied, .restricted, .writeOnly: return .denied
        case .notDetermined: return .unknown
        @unknown default: return .unknown
        }
    }

    /// Asks macOS for whatever is still undecided: calendars, then reminders.
    func requestAccess() {
        if access == .unknown {
            store.requestFullAccessToEvents { _, _ in
                DispatchQueue.main.async { CalendarController.shared.afterAccessChange(askTodos: true) }
            }
        } else if todoAccess == .unknown {
            afterAccessChange(askTodos: true)
        }
    }

    private func afterAccessChange(askTodos: Bool) {
        readAccess()
        reload()
        guard askTodos, todoAccess == .unknown else { return }
        store.requestFullAccessToReminders { _, _ in
            DispatchQueue.main.async { CalendarController.shared.afterAccessChange(askTodos: false) }
        }
    }

    func openPrivacySettings(reminders: Bool = false) {
        let pane = reminders ? "Privacy_Reminders" : "Privacy_Calendars"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Loading

    /// Reads today and tomorrow again, the to-dos, then raises what is due and waits for what comes next.
    func reload() {
        readAccess()
        if access == .granted {
            let cal = Calendar.current
            let dayStart = cal.startOfDay(for: Date())
            let end = cal.date(byAdding: .day, value: 2, to: dayStart) ?? Date().addingTimeInterval(2 * 86_400)
            let fresh = events(from: dayStart, to: end)
            if fresh != items { items = fresh }
        } else if !items.isEmpty {
            items = []
        }
        loadTodos()
        tick()
    }

    /// Events between two dates (the month the Calendar tab shows, or today and tomorrow).
    func events(from start: Date, to end: Date) -> [CalendarItem] {
        guard access == .granted else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate)
            .filter { $0.status != .canceled && !Self.declined($0) }
            .map(Self.item(from:))
    }

    private static func declined(_ e: EKEvent) -> Bool {
        e.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
    }

    private static func item(from e: EKEvent) -> CalendarItem {
        let notes = e.hasNotes ? e.notes : nil
        let color = e.calendar.map { hex($0.color) } ?? "#FF5A5F"
        return CalendarItem(
            id: e.calendarItemIdentifier + "@" + String(Int(e.startDate.timeIntervalSince1970)),
            title: (e.title?.isEmpty == false ? e.title! : String(localized: "calendar.untitled", defaultValue: "Untitled event")),
            start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
            location: e.location?.isEmpty == false ? e.location : nil,
            calendarColor: color,
            meetingURL: CalendarEngine.meetingURL(in: [e.url?.absoluteString, e.location, notes]))
    }

    nonisolated private static func hex(_ c: NSColor) -> String {
        guard let rgb = c.usingColorSpace(.sRGB) else { return "#FF5A5F" }
        return String(format: "#%02X%02X%02X", Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255), Int(rgb.blueComponent * 255))
    }

    // MARK: To-dos

    private func loadTodos() {
        guard todoAccess == .granted else {
            if !todos.isEmpty { todos = [] }
            return
        }
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: Date())
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart)
        let open = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: dayEnd, calendars: nil)
        let done = store.predicateForCompletedReminders(withCompletionDateStarting: dayStart, ending: nil, calendars: nil)
        store.fetchReminders(matching: open) { openList in
            let a = (openList ?? []).map(Self.todo(from:))
            self.store.fetchReminders(matching: done) { doneList in
                let b = (doneList ?? []).map(Self.todo(from:))
                DispatchQueue.main.async {
                    let me = CalendarController.shared
                    let next = CalendarEngine.todayTodos(a + b, now: Date())
                    if next != me.todos { me.todos = next }
                }
            }
        }
    }

    nonisolated private static func todo(from r: EKReminder) -> TodoItem {
        let comps = r.dueDateComponents
        let due = comps.flatMap { Calendar.current.date(from: $0) }
        return TodoItem(id: r.calendarItemIdentifier,
                        title: r.title?.isEmpty == false ? r.title! : "—",
                        isCompleted: r.isCompleted,
                        due: due,
                        hasTime: comps?.hour != nil,
                        completedAt: r.completionDate,
                        listColor: r.calendar.map { hex($0.color) } ?? "#8E939C")
    }

    /// When a typed to-do is due: the day it names (today by default) and its time, if it
    /// gave one or one was picked with the clock button (the picked one wins).
    static func due(for parsed: ParsedTodo, picked: (hour: Int, minute: Int)?, now: Date = Date()) -> DateComponents {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: parsed.dayOffset, to: cal.startOfDay(for: now)) ?? now
        var comps = cal.dateComponents([.year, .month, .day], from: day)
        if let picked {
            comps.hour = picked.hour; comps.minute = picked.minute
        } else if let h = parsed.hour {
            comps.hour = h; comps.minute = parsed.minute
        }
        return comps
    }

    /// A new to-do in the default Reminders list: "下午3点 交报告" is due today at 15:00 and
    /// rings then (an alarm, so the iPhone rings too); without a time it is due today.
    /// Returns what was added (its Reminders identifier, its title and when it is due), or nil.
    @discardableResult
    func addTodo(_ typed: String, picked: (hour: Int, minute: Int)? = nil) -> (id: String, title: String, due: DateComponents)? {
        let parsed = CalendarEngine.parseTodo(typed)
        let text = parsed.title
        guard !text.isEmpty, todoAccess == .granted,
              let list = store.defaultCalendarForNewReminders() else { return nil }
        let r = EKReminder(eventStore: store)
        r.title = text
        r.calendar = list
        let comps = Self.due(for: parsed, picked: picked)
        r.dueDateComponents = comps
        if comps.hour != nil, let at = Calendar.current.date(from: comps), at > Date() {
            r.addAlarm(EKAlarm(absoluteDate: at))
        }
        do {
            try store.save(r, commit: true)
            loadTodos()
            return (r.calendarItemIdentifier, text, comps)
        } catch {
            appendAppLog("calendar.log", "add todo failed: \(escapedForLog(error.localizedDescription))")
            return nil
        }
    }

    /// Undo for a to-do just added by voice.
    func removeTodo(id: String) {
        guard let r = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        do {
            try store.remove(r, commit: true)
        } catch {
            appendAppLog("calendar.log", "remove todo failed: \(escapedForLog(error.localizedDescription))")
        }
        loadTodos()
    }

    /// Asks macOS for Reminders when it hasn't been asked yet; `done` says whether they are allowed.
    func requestTodoAccess(_ done: @escaping @MainActor (Bool) -> Void) {
        readAccess()
        guard todoAccess == .unknown else { done(todoAccess == .granted); return }
        store.requestFullAccessToReminders { _, _ in
            DispatchQueue.main.async {
                CalendarController.shared.readAccess()
                CalendarController.shared.reload()
                done(CalendarController.shared.todoAccess == .granted)
            }
        }
    }

    func toggleTodo(_ item: TodoItem) {
        guard let r = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        r.isCompleted.toggle()
        if let idx = todos.firstIndex(where: { $0.id == item.id }) {
            todos[idx].isCompleted = r.isCompleted   // tick at once; the reload sorts it
        }
        do {
            try store.save(r, commit: true)
        } catch {
            appendAppLog("calendar.log", "toggle todo failed: \(escapedForLog(error.localizedDescription))")
        }
        loadTodos()
    }

    func openReminders() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init(), completionHandler: nil)
        }
    }

    // MARK: Clock

    private func tick() {
        let now = Date()
        if Self.remindersEnabled, access == .granted {
            let due = CalendarEngine.due(items, leads: Self.leads, after: lastCheck, upTo: now)
            if let last = due.last { surface(last) }
        }
        lastCheck = now
        scheduleNext()
    }

    fileprivate func scheduleNext() {
        timer?.invalidate()
        timer = nil
        guard access == .granted || todoAccess == .granted else { return }
        let now = Date()
        // Also wake at midnight, to read the new day.
        let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0, second: 5),
                                                 matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600)
        var fire = midnight
        if Self.remindersEnabled, let next = CalendarEngine.nextWake(items, leads: Self.leads, now: now), next < fire { fire = next }
        if let until = noticeUntil, until > now, until < fire { fire = until }
        let t = Timer(fire: fire.addingTimeInterval(0.2), interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated {
                let me = CalendarController.shared
                me.timer = nil
                if Calendar.current.isDateInToday(me.lastCheck) { me.tick() } else { me.reload() }
            }
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: What Today says

    /// While a reminder is fresh, the event it is about; otherwise CalendarEngine.focus.
    func focus(at date: Date) -> CalendarItem? {
        if let notice, let until = noticeUntil, date < until,
           let item = items.first(where: { $0.id == notice.eventId }), item.end > date {
            return item
        }
        return CalendarEngine.focus(items, now: date)
    }

    var focus: CalendarItem? { focus(at: Date()) }

    func agenda(at date: Date) -> [CalendarItem] { CalendarEngine.agenda(items, now: date) }

    /// "In 12 min", "In 1 h 20", "Starting now", "Until 15:00".
    static func relative(_ item: CalendarItem, at now: Date) -> String {
        if item.isOngoing(at: now) {
            if item.start.timeIntervalSince(now) > -60 {
                return String(localized: "calendar.now", defaultValue: "Starting now")
            }
            return String(format: String(localized: "calendar.until", defaultValue: "Until %@"), time(item.end))
        }
        let m = CalendarEngine.minutesUntil(item.start, now: now)
        if m == 0 { return String(localized: "calendar.now", defaultValue: "Starting now") }
        if m < 60 { return String(format: String(localized: "calendar.inMinutes", defaultValue: "In %d min"), m) }
        if !Calendar.current.isDate(item.start, inSameDayAs: now) {
            return String(format: String(localized: "calendar.tomorrowAt", defaultValue: "Tomorrow %@"), time(item.start))
        }
        let h = m / 60, r = m % 60
        if r == 0 { return String(format: String(localized: "calendar.inHours", defaultValue: "In %d h"), h) }
        return String(format: String(localized: "calendar.inHoursMinutes", defaultValue: "In %1$d h %2$d"), h, r)
    }

    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("jj:mm")
        return f.string(from: d)
    }

    /// One line about the next meeting, for tooltips: "In 12 min · Weekly sync".
    func summary(at date: Date) -> String? {
        guard let f = focus(at: date) else { return nil }
        return Self.relative(f, at: date) + " · " + f.title
    }

    /// The compact island's short countdown, within the hour before the next event.
    func compactLabel(at date: Date) -> String? {
        // The next meeting not started yet, even while another one runs.
        guard Self.remindersEnabled, access == .granted,
              let next = CalendarEngine.upcoming(items, now: date).first(where: { $0.start > date }) else { return nil }
        return CalendarEngine.compactCountdown(to: next.start, now: date, window: 60)
    }

    // MARK: Actions

    func join(_ item: CalendarItem) {
        if let url = item.meetingURL { NSWorkspace.shared.open(url) }
    }

    /// Opens the event's day in Calendar.app.
    func openInCalendar(_ item: CalendarItem? = nil, day: Date? = nil) {
        let date = item?.start ?? day ?? Date()
        if let url = URL(string: "ical://ekevent/?date=\(Int(date.timeIntervalSinceReferenceDate))"),
           NSWorkspace.shared.open(url) { return }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init(), completionHandler: nil)
        }
    }

    // MARK: Pop-up reminder

    /// A meeting is about to start: the island opens onto Today, unless the user is busy in an
    /// approval, a question or something they are typing; then the compact countdown and the
    /// sound are the reminder.
    private func surface(_ reminder: CalendarReminder) {
        guard let item = items.first(where: { $0.id == reminder.eventId }) else { return }
        notice = reminder
        noticeUntil = Date().addingTimeInterval(reminder.lead == 0 ? 120 : 60)
        let state = AppState.shared
        TodayWeather.shared.refresh()   // cached 15 min; Today shows it right away
        if canSurface(in: state) {
            if state.mode != .expanded {
                NotificationCenter.default.post(name: .hookExpand, object: IslandView.today)
            } else {
                state.view = .today
            }
        }
        SoundEngine.shared.play(reminder.lead <= 1 ? "approval" : "peek")
        appendAppLog("calendar.log", "reminder \(reminder.lead) min · \(escapedForLog(item.title))")
    }

    private func canSurface(in state: AppState) -> Bool {
        if state.pendingApproval != nil || state.pendingQuestion != nil { return false }
        if state.mode != .expanded { return true }
        switch state.view {
        case .overview, .empty, .finished, .error, .today, .calendar: return true
        default: return false
        }
    }
}
