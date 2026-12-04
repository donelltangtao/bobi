import Foundation

// Standalone checks for CalendarEngine. Not part of the app target.
//   swiftc -parse-as-library -o /tmp/calendar-engine-tests \
//     Bobi/Sources/App/CalendarEngine.swift Bobi/Tests/CalendarEngineTests.swift \
//     && /tmp/calendar-engine-tests

@main
struct CalendarEngineTests {
    static func main() {
        var failed = 0
        func check(_ label: String, _ ok: Bool, _ detail: String = "") {
            if ok { print("  ✓ \(label)") } else { failed += 1; print("  ✗ \(label) \(detail)") }
        }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        // 2026-12-03 10:00 Shanghai
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 10))!
        func at(_ h: Int, _ m: Int = 0, day: Int = 3) -> Date {
            cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!
        }
        func item(_ id: String, _ s: Date, _ e: Date, allDay: Bool = false, url: URL? = nil) -> CalendarItem {
            CalendarItem(id: id, title: id, start: s, end: e, isAllDay: allDay, location: nil,
                         calendarColor: "#FF0000", meetingURL: url)
        }

        // Meeting links
        let tencent = CalendarEngine.meetingURL(in: [nil, "会议室 3", "点击链接入会：https://meeting.tencent.com/dm/AbCd123 #腾讯会议：123-456"])
        check("tencent link from notes", tencent?.host == "meeting.tencent.com")
        check("feishu link", CalendarEngine.meetingURL(in: ["https://vc.feishu.cn/j/123456789"])?.host == "vc.feishu.cn")
        check("zoom subdomain", CalendarEngine.meetingURL(in: ["Join: https://us02web.zoom.us/j/8812345?pwd=x"]) != nil)
        check("google meet", CalendarEngine.meetingURL(in: ["meet https://meet.google.com/abc-defg-hij"]) != nil)
        check("wemeet scheme", CalendarEngine.meetingURL(in: ["wemeet://page/inmeeting?meeting_code=123"]) != nil)
        check("plain web link ignored", CalendarEngine.meetingURL(in: ["https://example.com/agenda", "Room 4"]) == nil)
        check("lookalike host ignored", CalendarEngine.meetingURL(in: ["https://notzoom.us/j/1"]) == nil)
        check("url field first", CalendarEngine.meetingURL(in: ["https://meet.google.com/a", "https://zoom.us/j/1"])?.host == "meet.google.com")

        // Focus
        let a = item("a", at(9, 30), at(10, 30))
        let b = item("b", at(10, 3), at(11))
        let c = item("c", at(14), at(15))
        let d = item("d", at(0), at(0, day: 4), allDay: true)
        let done = item("done", at(8), at(9))
        check("upcoming drops past and all-day", CalendarEngine.upcoming([a, b, c, d, done], now: now).map(\.id) == ["a", "b", "c"])
        check("next meeting within 5 min wins over running one", CalendarEngine.focus([a, b, c], now: now)?.id == "b")
        check("running meeting otherwise", CalendarEngine.focus([a, c], now: now)?.id == "a")
        check("next event when nothing runs", CalendarEngine.focus([c, done], now: now)?.id == "c")
        check("nothing left", CalendarEngine.focus([done, d], now: now) == nil)

        // Agenda
        let tomorrow = item("t", at(9, day: 4), at(10, day: 4))
        check("agenda: all-day first, today only", CalendarEngine.agenda([c, tomorrow, d, a, done], now: now, calendar: cal).map(\.id) == ["d", "a", "c"])

        // Reminders
        check("sanitize leads", CalendarEngine.sanitize(leads: [1, 10, 10, -3, 0, 500]) == [10, 1, 0])
        let rs = CalendarEngine.reminders([c, a], leads: [10, 1], now: now)
        check("reminders for future events only", rs.map(\.lead) == [10, 1] && rs.allSatisfy { $0.eventId == "c" })
        check("reminder time", rs.first?.fireAt == at(13, 50))

        // Due: a Mac waking up after both reminders raises one card, the latest.
        let dueAfterSleep = CalendarEngine.due([c], leads: [10, 1], after: at(13, 40), upTo: at(13, 59, day: 3).addingTimeInterval(30))
        check("one card per event after sleep", dueAfterSleep.count == 1 && dueAfterSleep.first?.lead == 1)
        let dueLate = CalendarEngine.due([c], leads: [10, 1], after: at(13, 40), upTo: at(14, 30))
        check("no reminder for a meeting long started", dueLate.isEmpty)
        let dueOnTime = CalendarEngine.due([c], leads: [10, 1], after: at(13, 49), upTo: at(13, 50))
        check("10-minute reminder on time", dueOnTime.map(\.lead) == [10])

        // Wake
        check("next wake is the next reminder", CalendarEngine.nextWake([c], leads: [10], now: now) == at(13, 50))
        check("next wake is an end when it comes first", CalendarEngine.nextWake([a, c], leads: [10], now: now) == at(10, 30))
        check("nothing to wait for", CalendarEngine.nextWake([done, d], leads: [10], now: now) == nil)

        // Countdown
        check("rounds up", CalendarEngine.minutesUntil(now.addingTimeInterval(59), now: now) == 1)
        check("zero when started", CalendarEngine.minutesUntil(now.addingTimeInterval(-5), now: now) == 0)
        check("compact minutes", CalendarEngine.compactCountdown(to: now.addingTimeInterval(12 * 60), now: now) == "12′")
        check("compact hours", CalendarEngine.compactCountdown(to: now.addingTimeInterval(80 * 60), now: now, window: 120) == "1h20")
        check("compact past window", CalendarEngine.compactCountdown(to: now.addingTimeInterval(61 * 60), now: now) == nil)

        // To-dos
        func todo(_ id: String, due: Date?, time: Bool = false, done: Date? = nil) -> TodoItem {
            TodoItem(id: id, title: id, isCompleted: done != nil, due: due, hasTime: time, completedAt: done, listColor: "#000")
        }
        let todos = [todo("undated", due: nil), todo("late", due: at(0, day: 1)), todo("at3", due: at(15), time: true),
                     todo("tomorrow", due: at(0, day: 4)), todo("doneToday", due: nil, done: at(9)),
                     todo("doneYesterday", due: nil, done: at(9, day: 2)), todo("morning", due: at(0))]
        check("today todos order", CalendarEngine.todayTodos(todos, now: now, calendar: cal).map(\.id)
              == ["late", "morning", "at3", "undated", "doneToday"])
        check("overdue by day", todo("late", due: at(0, day: 1)).isOverdue(at: now, calendar: cal))
        check("due today not overdue", !todo("m", due: at(0)).isOverdue(at: now, calendar: cal))
        check("timed overdue", todo("t", due: at(9), time: true).isOverdue(at: now, calendar: cal))

        // Month grid: December 2026 starts on a Tuesday.
        var monday = cal; monday.firstWeekday = 2
        let grid = CalendarEngine.monthGrid(for: now, calendar: monday)
        check("grid whole weeks", grid.count % 7 == 0 && grid.count == 35)
        check("grid starts on Monday Nov 30", cal.component(.day, from: grid[0]) == 30 && cal.component(.weekday, from: grid[0]) == 2)
        var sunday = cal; sunday.firstWeekday = 1
        check("sunday-first grid", cal.component(.day, from: CalendarEngine.monthGrid(for: now, calendar: sunday)[0]) == 29)
        check("events on day", CalendarEngine.events(on: now, in: [c, tomorrow, d, a], calendar: cal).map(\.id) == ["d", "a", "c"])
        check("events on next day", CalendarEngine.events(on: at(12, day: 4), in: [c, tomorrow, d], calendar: cal).map(\.id) == ["t"])

        // Weather codes
        check("weather kinds", WeatherKind(code: 0) == .clear && WeatherKind(code: 63) == .rain
              && WeatherKind(code: 95) == .thunder && WeatherKind(code: 73) == .snow && WeatherKind(code: 2) == .partly)
        check("wet", WeatherKind(code: 81).isWet && !WeatherKind(code: 3).isWet)

        // Typing a to-do with its time
        func parsed(_ t: String) -> String {
            let p = CalendarEngine.parseTodo(t)
            return "\(p.title)|\(p.dayOffset)|\(p.hour.map(String.init) ?? "-"):\(p.minute)"
        }
        check("下午3点", parsed("下午3点 交报告") == "交报告|0|15:0", parsed("下午3点 交报告"))
        check("15:30", parsed("15:30 开会") == "开会|0|15:30", parsed("15:30 开会"))
        check("full-width colon", parsed("开会 9：05") == "开会|0|9:5", parsed("开会 9：05"))
        check("明天9点半", parsed("明天9点半 打电话") == "打电话|1|9:30", parsed("明天9点半 打电话"))
        check("晚上8点15分", parsed("晚上8点15分给妈妈打电话") == "给妈妈打电话|0|20:15", parsed("晚上8点15分给妈妈打电话"))
        check("繁體 下午3點", parsed("下午3點 交報告") == "交報告|0|15:0", parsed("下午3點 交報告"))
        check("中午12点", parsed("中午12点 吃饭") == "吃饭|0|12:0", parsed("中午12点 吃饭"))
        check("后天 no time", parsed("后天 交房租") == "交房租|2|-:0", parsed("后天 交房租"))
        check("7pm", parsed("call mum 7pm") == "call mum|0|19:0", parsed("call mum 7pm"))
        check("no time", parsed("买牛奶") == "买牛奶|0|-:0", parsed("买牛奶"))
        check("bare number kept", parsed("买3瓶水") == "买3瓶水|0|-:0", parsed("买3瓶水"))
        check("only a time keeps text", parsed("15:00") == "15:00|0|15:0", parsed("15:00"))

        // Spoken to-dos (now: Thursday 2026-12-03 10:00, Shanghai)
        func spoken(_ t: String) -> String {
            let p = CalendarEngine.parseTodo(t, now: now, calendar: cal)
            return "\(p.title)|\(p.dayOffset)|\(p.hour.map(String.init) ?? "-"):\(p.minute)"
        }
        let cases: [(String, String)] = [
            ("明天下午三点给王总打电话。", "给王总打电话|1|15:0"),
            ("下午三点半开会", "开会|0|15:30"),
            ("晚上八点十五分给妈妈打电话", "给妈妈打电话|0|20:15"),
            ("十二点吃饭", "吃饭|0|12:0"),
            ("下午两点钟交报告", "交报告|0|14:0"),
            ("周五交报告", "交报告|1|-:0"),
            ("星期一上午十点例会", "例会|4|10:0"),
            ("下周三去体检", "去体检|6|-:0"),
            ("周四买菜", "买菜|0|-:0"),
            ("12月10号交房租", "交房租|7|-:0"),
            ("十二月十号交房租", "交房租|7|-:0"),
            ("1号还信用卡", "还信用卡|29|-:0"),
            ("半小时后喝水", "喝水|0|10:30"),
            ("两个小时以后给客户回电话", "给客户回电话|0|12:0"),
            ("三天后续费", "续费|3|-:0"),
            ("明天早上跑步", "跑步|1|9:0"),
            ("明早跑步", "跑步|1|9:0"),
            ("今晚看电影", "看电影|0|20:0"),
            ("大后天出差", "出差|3|-:0"),
            ("买一个蛋糕", "买一个蛋糕|0|-:0"),
            ("买两瓶水", "买两瓶水|0|-:0"),
        ]
        for (input, expected) in cases {
            check("spoken: \(input)", spoken(input) == expected, spoken(input))
        }
        check("chinese numbers", CalendarEngine.chineseNumber("十五") == 15 && CalendarEngine.chineseNumber("二十三") == 23
              && CalendarEngine.chineseNumber("十") == 10 && CalendarEngine.chineseNumber("两") == 2 && CalendarEngine.chineseNumber("三十十") == nil)

        print(failed == 0 ? "All calendar checks passed." : "\(failed) check(s) failed.")
        exit(failed == 0 ? 0 : 1)
    }
}
