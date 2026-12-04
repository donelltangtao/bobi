import Foundation

// MARK: - Calendar pill: pure logic
//
// Everything here is free of EventKit and AppKit so it can be checked on its own
// (Bobi/Tests/CalendarEngineTests.swift). CalendarController feeds it the events
// EventKit returns and turns its answers into the pill, the card and the reminders.

/// One event, as the pill sees it.
struct CalendarItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let location: String?
    /// Hex colour of the calendar the event belongs to.
    let calendarColor: String
    /// A link to join the call, found in the URL, location or notes.
    let meetingURL: URL?

    func isOngoing(at now: Date) -> Bool { !isAllDay && start <= now && now < end }
}

/// A reminder the pill raises before an event starts.
struct CalendarReminder: Equatable, Sendable {
    let eventId: String
    /// Minutes before the start; 0 means "starting now".
    let lead: Int
    let fireAt: Date
}

enum CalendarEngine {

    // MARK: Meeting links

    /// Hosts of the video-call services people paste into invitations.
    static let meetingHosts: [String] = [
        "meeting.tencent.com", "voovmeeting.com",            // 腾讯会议 / VooV
        "vc.feishu.cn", "vc.larksuite.com",                  // 飞书 / Lark
        "meeting.dingtalk.com",                              // 钉钉
        "zoom.us", "zoom.com", "zoom.com.cn",
        "meet.google.com",
        "teams.microsoft.com", "teams.live.com",
        "webex.com", "whereby.com", "meet.jit.si",
        "facetime.apple.com",
    ]

    /// App schemes that open a call directly.
    static let meetingSchemes: Set<String> = ["wemeet", "zoommtg", "msteams", "feishu", "lark", "dingtalk"]

    private static let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// The first link in `texts` that joins a call, in the order given (URL field, location, notes).
    static func meetingURL(in texts: [String?]) -> URL? {
        for text in texts {
            guard let text, !text.isEmpty else { continue }
            if let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), isMeeting(url) {
                return url
            }
            let range = NSRange(text.startIndex..., in: text)
            for match in linkDetector?.matches(in: text, range: range) ?? [] {
                if let url = match.url, isMeeting(url) { return url }
            }
        }
        return nil
    }

    static func isMeeting(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        if meetingSchemes.contains(scheme) { return true }
        guard scheme == "https" || scheme == "http", let host = url.host?.lowercased() else { return false }
        return meetingHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    // MARK: Agenda

    /// Timed events not over yet, soonest first. All-day events never drive the countdown.
    static func upcoming(_ items: [CalendarItem], now: Date) -> [CalendarItem] {
        items.filter { !$0.isAllDay && $0.end > now }
             .sorted { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) }
    }

    /// The event the pill talks about: the one under way (the latest started), else the next one.
    static func focus(_ items: [CalendarItem], now: Date) -> CalendarItem? {
        let list = upcoming(items, now: now)
        if let ongoing = list.filter({ $0.isOngoing(at: now) }).max(by: { $0.start < $1.start }) {
            // A meeting about to start beats one already running for a while.
            if let next = list.first(where: { $0.start > now }),
               next.start.timeIntervalSince(now) <= 5 * 60 {
                return next
            }
            return ongoing
        }
        return list.first
    }

    /// Today's agenda for the card: all-day events first, then timed events not over yet.
    static func agenda(_ items: [CalendarItem], now: Date, calendar: Calendar = .current) -> [CalendarItem] {
        let dayStart = calendar.startOfDay(for: now)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? now
        let allDay = items.filter { $0.isAllDay && $0.start < dayEnd && $0.end > dayStart }
        var seen = Set<String>()
        let uniqueAllDay = allDay.filter { seen.insert($0.id).inserted }.sorted { $0.title < $1.title }
        let timed = upcoming(items, now: now).filter { calendar.isDate($0.start, inSameDayAs: now) || $0.isOngoing(at: now) }
        return uniqueAllDay + timed
    }

    // MARK: Reminders

    /// Leads in minutes, largest first, without duplicates or negatives.
    static func sanitize(leads: [Int]) -> [Int] {
        Array(Set(leads.filter { $0 >= 0 && $0 <= 120 })).sorted(by: >)
    }

    /// Reminders still to come after `now`, soonest first.
    static func reminders(_ items: [CalendarItem], leads: [Int], now: Date) -> [CalendarReminder] {
        let leads = sanitize(leads: leads)
        var out: [CalendarReminder] = []
        for item in items where !item.isAllDay && item.start > now {
            for lead in leads {
                let at = item.start.addingTimeInterval(TimeInterval(-lead * 60))
                if at > now { out.append(CalendarReminder(eventId: item.id, lead: lead, fireAt: at)) }
            }
        }
        return out.sorted { ($0.fireAt, $0.eventId) < ($1.fireAt, $1.eventId) }
    }

    /// The reminders whose time has come in (after, upTo], the latest per event only:
    /// a Mac waking after both "10 min" and "1 min" passed raises one card, not two.
    static func due(_ items: [CalendarItem], leads: [Int], after: Date, upTo: Date) -> [CalendarReminder] {
        let all = reminders(items, leads: leads, now: after).filter { $0.fireAt <= upTo }
        var latest: [String: CalendarReminder] = [:]
        for r in all {
            // Starting events already past their start are not raised any more.
            guard let item = items.first(where: { $0.id == r.eventId }), item.start.addingTimeInterval(60) > upTo else { continue }
            if let prev = latest[r.eventId], prev.fireAt >= r.fireAt { continue }
            latest[r.eventId] = r
        }
        return latest.values.sorted { $0.fireAt < $1.fireAt }
    }

    /// When the controller must wake next: the next reminder, or the next start/end that
    /// changes what the pill says. Nil when nothing is left to wait for.
    static func nextWake(_ items: [CalendarItem], leads: [Int], now: Date) -> Date? {
        var candidates = reminders(items, leads: leads, now: now).map(\.fireAt)
        for item in items where !item.isAllDay {
            if item.start > now { candidates.append(item.start) }
            if item.end > now { candidates.append(item.end) }
        }
        return candidates.min()
    }

    // MARK: Countdown

    /// Whole minutes until `date`, rounded up (59 s left reads "1").
    static func minutesUntil(_ date: Date, now: Date) -> Int {
        let s = date.timeIntervalSince(now)
        return s <= 0 ? 0 : Int((s / 60).rounded(.up))
    }

    /// The short countdown for the compact island: "12′", "1h20", or nil past `window`.
    static func compactCountdown(to start: Date, now: Date, window: Int = 60) -> String? {
        let m = minutesUntil(start, now: now)
        guard m <= window else { return nil }
        if m < 60 { return "\(m)′" }
        let h = m / 60, r = m % 60
        return r == 0 ? "\(h)h" : "\(h)h\(String(format: "%02d", r))"
    }
}

// MARK: - To-dos (Reminders)

/// One reminder from Reminders.app, as the Today page shows it.
struct TodoItem: Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var isCompleted: Bool
    /// Due day (and time, when the reminder has one).
    let due: Date?
    let hasTime: Bool
    let completedAt: Date?
    let listColor: String

    func isOverdue(at now: Date, calendar: Calendar = .current) -> Bool {
        guard !isCompleted, let due else { return false }
        return hasTime ? due < now : due < calendar.startOfDay(for: now)
    }
}

extension CalendarEngine {

    /// The Today list: open items first (overdue, then by time, then undated), then the ones
    /// ticked off today. Items finished before today are dropped.
    static func todayTodos(_ items: [TodoItem], now: Date, calendar: Calendar = .current) -> [TodoItem] {
        let dayStart = calendar.startOfDay(for: now)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? now
        let open = items.filter { !$0.isCompleted && ($0.due == nil || $0.due! < dayEnd) }
            .sorted { a, b in
                switch (a.due, b.due) {
                case let (x?, y?): return x != y ? x < y : a.title < b.title
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return a.title < b.title
                }
            }
        let done = items.filter { $0.isCompleted && ($0.completedAt ?? .distantPast) >= dayStart }
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        return open + done
    }

    // MARK: Month grid

    /// The days shown for `month`: whole weeks, starting on the calendar's first weekday,
    /// padded with the neighbouring months' days.
    static func monthGrid(for month: Date, calendar: Calendar = .current) -> [Date] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        let first = interval.start
        let weekday = calendar.component(.weekday, from: first)
        let lead = (weekday - calendar.firstWeekday + 7) % 7
        let daysInMonth = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        let cells = Int(ceil(Double(lead + daysInMonth) / 7.0)) * 7
        guard let start = calendar.date(byAdding: .day, value: -lead, to: first) else { return [] }
        return (0..<cells).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    /// Events touching `day` (all-day ones first, then by start).
    static func events(on day: Date, in items: [CalendarItem], calendar: Calendar = .current) -> [CalendarItem] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return items.filter { $0.start < end && $0.end > start && ($0.end > $0.start || $0.start >= start) }
            .sorted { a, b in
                if a.isAllDay != b.isAllDay { return a.isAllDay }
                return (a.start, a.title) < (b.start, b.title)
            }
    }
}

// MARK: - Weather codes (WMO, as Open-Meteo returns them)

enum WeatherKind: String, Sendable {
    case clear, partly, cloudy, fog, drizzle, rain, snow, showers, thunder

    init(code: Int) {
        switch code {
        case 0: self = .clear
        case 1, 2: self = .partly
        case 3: self = .cloudy
        case 45, 48: self = .fog
        case 51...57: self = .drizzle
        case 61...67: self = .rain
        case 71...77, 85, 86: self = .snow
        case 80...82: self = .showers
        case 95...99: self = .thunder
        default: self = .cloudy
        }
    }

    /// SF Symbol, the day or night variant where there is one.
    func symbol(night: Bool) -> String {
        switch self {
        case .clear: return night ? "moon.stars.fill" : "sun.max.fill"
        case .partly: return night ? "cloud.moon.fill" : "cloud.sun.fill"
        case .cloudy: return "cloud.fill"
        case .fog: return "cloud.fog.fill"
        case .drizzle: return "cloud.drizzle.fill"
        case .rain: return "cloud.rain.fill"
        case .snow: return "cloud.snow.fill"
        case .showers: return "cloud.heavyrain.fill"
        case .thunder: return "cloud.bolt.rain.fill"
        }
    }

    var isWet: Bool { [.drizzle, .rain, .showers, .thunder].contains(self) }
}

// MARK: - Typing a to-do with its time

/// What the to-do field understood: "下午3点 交报告", "15:30 开会", "明天9点半 打电话",
/// "call mum 7pm". The words that gave the time are taken out of the title.
struct ParsedTodo: Equatable, Sendable {
    var title: String
    /// Days from today (0 today, 1 tomorrow, 2 the day after).
    var dayOffset: Int = 0
    var hour: Int?
    var minute: Int = 0
}

extension CalendarEngine {

    static func parseTodo(_ raw: String, now: Date = Date(), calendar: Calendar = .current) -> ParsedTodo {
        // Spoken numbers before a time word become digits: "下午三点半" → "下午3点半".
        var text = chineseNumbersToDigits(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        var out = ParsedTodo(title: text)
        let today = calendar.startOfDay(for: now)

        func cut(_ range: Range<String.Index>) {
            text.removeSubrange(range)
        }
        func firstMatch(_ pattern: String) -> (NSTextCheckingResult, NSString)? {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
            let ns = text as NSString
            guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
            return (m, ns)
        }
        func group(_ m: NSTextCheckingResult, _ ns: NSString, _ i: Int) -> String? {
            m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i))
        }
        func finish() -> ParsedTodo {
            let title = text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            out.title = title.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : title
            return out
        }

        // In a while: "半小时后", "2个小时以后", "10分钟之后", "3天后".
        if let (m, ns) = firstMatch("(\\d{1,3}|半)\\s*(?:个|個)?\\s*(小时|小時|钟头|鐘頭|分钟|分鐘|天)\\s*(?:后|後|以后|以後|之后|之後)"),
           let amount = group(m, ns, 1), let unit = group(m, ns, 2), let r = Range(m.range, in: text) {
            let n = amount == "半" ? 0.5 : Double(amount) ?? 0
            let seconds: Double
            switch unit {
            case "天": seconds = n * 86_400
            case "分钟", "分鐘": seconds = n * 60
            default: seconds = n * 3_600
            }
            let at = now.addingTimeInterval(seconds)
            out.dayOffset = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: at)).day ?? 0
            if unit != "天" {
                out.hour = calendar.component(.hour, from: at)
                out.minute = calendar.component(.minute, from: at)
            }
            cut(r)
            return finish()
        }

        // A weekday: "周五", "星期三", "下周一", "下下周日", "这周五".
        if let (m, ns) = firstMatch("(下下|下|这|這|本)?\\s*(?:周|週|星期|礼拜|禮拜)([一二三四五六日天1-7])"),
           let day = group(m, ns, 2), let r = Range(m.range, in: text) {
            let index = ["一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "日": 7, "天": 7,
                         "1": 1, "2": 2, "3": 3, "4": 4, "5": 5, "6": 6, "7": 7][day] ?? 1
            // Monday 1 … Sunday 7, from Calendar's Sunday 1 … Saturday 7.
            let todayIndex = (calendar.component(.weekday, from: now) + 5) % 7 + 1
            var ahead = (index - todayIndex + 7) % 7
            switch group(m, ns, 1) {
            case "下": ahead = (index - todayIndex) + 7
            case "下下": ahead = (index - todayIndex) + 14
            case "这", "這", "本": ahead = index - todayIndex
            default: break
            }
            out.dayOffset = max(0, ahead)
            cut(r)
        } else if let (m, ns) = firstMatch("(?:(\\d{1,2})\\s*月\\s*)?(\\d{1,2})\\s*[号號日]"),
                  let dayText = group(m, ns, 2), let dayNumber = Int(dayText), (1...31).contains(dayNumber),
                  let r = Range(m.range, in: text) {
            // A date: "12月10号", "10号" (this month, or the next when it has passed).
            var comps = calendar.dateComponents([.year, .month], from: now)
            if let month = group(m, ns, 1).flatMap(Int.init), (1...12).contains(month) {
                comps.month = month
            }
            comps.day = dayNumber
            if var date = calendar.date(from: comps) {
                if date < today {
                    date = calendar.date(byAdding: group(m, ns, 1) == nil ? .month : .year, value: 1, to: date) ?? date
                }
                out.dayOffset = calendar.dateComponents([.day], from: today, to: date).day ?? 0
                cut(r)
            }
        }

        // Day words.
        if out.dayOffset == 0 {
            for (word, offset) in [("大后天", 3), ("大後天", 3), ("后天", 2), ("後天", 2), ("明天", 1), ("明早", 1),
                                   ("今天", 0), ("今晚", 0), ("tomorrow", 1), ("today", 0)] {
                if let r = text.range(of: word, options: .caseInsensitive) {
                    out.dayOffset = offset
                    // "明早" / "今晚" also say the part of the day.
                    let part = word == "明早" ? "早上" : (word == "今晚" ? "晚上" : "")
                    text.replaceSubrange(r, with: part)
                    break
                }
            }
        }

        // 15:30 / 9：05 (full-width colon too), optionally with a part of day before it.
        let periods = "(凌晨|早上|上午|中午|下午|傍晚|晚上)?"
        let patterns: [(String, (NSTextCheckingResult, NSString) -> (Int, Int, String?)?)] = [
            (periods + "\\s*(\\d{1,2})[:：](\\d{2})", { m, s in
                let p = m.range(at: 1).location != NSNotFound ? s.substring(with: m.range(at: 1)) : nil
                return (Int(s.substring(with: m.range(at: 2)))!, Int(s.substring(with: m.range(at: 3)))!, p)
            }),
            // 3点 / 3点半 / 3点15(分) / 下午3点 / 十点? (digits only, by design)
            (periods + "\\s*(\\d{1,2})\\s*[点點时時](?:钟|鐘)?(半|(\\d{1,2})分?)?", { m, s in
                let p = m.range(at: 1).location != NSNotFound ? s.substring(with: m.range(at: 1)) : nil
                var minute = 0
                if m.range(at: 3).location != NSNotFound {
                    let tail = s.substring(with: m.range(at: 3))
                    minute = tail == "半" ? 30 : Int(s.substring(with: m.range(at: 4))) ?? 0
                }
                return (Int(s.substring(with: m.range(at: 2)))!, minute, p)
            }),
            // 7pm / 7:30pm / 11 am
            ("\\b(\\d{1,2})(?:[:.](\\d{2}))?\\s*(am|pm)\\b", { m, s in
                let h = Int(s.substring(with: m.range(at: 1)))!
                let mm = m.range(at: 2).location != NSNotFound ? Int(s.substring(with: m.range(at: 2)))! : 0
                return (h, mm, s.substring(with: m.range(at: 3)).lowercased())
            }),
        ]
        for (pattern, read) in patterns {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let ns = text as NSString
            guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
                  let (h0, minute, period) = read(m, ns) else { continue }
            var h = h0
            switch period {
            case "下午", "傍晚", "晚上", "pm": if h < 12 { h += 12 }
            case "中午": if h < 11 { h += 12 }
            case "凌晨", "早上", "上午", "am": if h == 12 { h = 0 }
            default: break
            }
            guard (0...23).contains(h), (0...59).contains(minute),
                  let r = Range(m.range, in: text) else { continue }
            out.hour = h
            out.minute = minute
            cut(r)
            break
        }

        // A part of the day without a time: "明天早上 跑步" is due at 9.
        if out.hour == nil {
            for (word, hour) in [("凌晨", 6), ("早上", 9), ("上午", 10), ("中午", 12), ("下午", 15),
                                 ("傍晚", 18), ("晚上", 20)] {
                if let r = text.range(of: word) {
                    out.hour = hour
                    out.minute = 0
                    cut(r)
                    break
                }
            }
        }
        return finish()
    }

    /// "三点" → "3点", "十二月十号" → "12月10号", "两个小时后" → "2个小时后": spoken numbers
    /// (0–99) before a word of time become digits; other numbers ("一个蛋糕") stay as they are.
    static func chineseNumbersToDigits(_ text: String) -> String {
        let pattern = "([零〇一二两兩三四五六七八九十]{1,3})(?=\\s*(?:点|點|时(?!候)|時(?!候)|分钟|分鐘|分|号|號|日|月|个小时|個小時|个钟头|個鐘頭|小时|小時|钟头|鐘頭|天(?:后|後|以后|以後|之后|之後)))"
        guard let re = try? NSRegularExpression(pattern: pattern) else { return text }
        var out = text
        let ns = text as NSString
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
            guard let value = chineseNumber(ns.substring(with: m.range(at: 1))),
                  let r = Range(m.range(at: 1), in: out) else { continue }
            out.replaceSubrange(r, with: String(value))
        }
        return out
    }

    /// "十五" → 15, "二十" → 20, "两" → 2; nil for anything else.
    static func chineseNumber(_ s: String) -> Int? {
        let digits: [Character: Int] = ["零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "兩": 2, "三": 3, "四": 4,
                                        "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        let chars = Array(s)
        if let i = chars.firstIndex(of: "十") {
            let tens = i == 0 ? 1 : (i == 1 ? digits[chars[0]] : nil)
            let ones = i == chars.count - 1 ? 0 : (i == chars.count - 2 ? digits[chars[i + 1]] : nil)
            guard let tens, let ones, chars.filter({ $0 == "十" }).count == 1 else { return nil }
            return tens * 10 + ones
        }
        guard chars.count == 1, let d = digits[chars[0]] else { return nil }
        return d
    }
}
