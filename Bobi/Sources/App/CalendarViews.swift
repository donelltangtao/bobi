import SwiftUI

// MARK: - Shared look

@MainActor
private enum TodayStyle {
    static let accent = Color(hex: "#FF5A5F")
    static let text = Color(hex: "#F5F6F8")
    static let body = Color(hex: "#C5C8CD")
    static let muted = Color(hex: "#8E939C")
    static let faint = Color(hex: "#6B7079")
    static let row = Color.white.opacity(0.04)

    static func capsuleButton(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(filled ? Color(hex: "#1A0607") : Color(hex: "#E8E9EC"))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(filled ? accent : Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .layoutPriority(2)
    }

    static func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(muted)
            .textCase(.uppercase)
    }

    static func dayLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("MMMd EEEE")
        return f.string(from: date)
    }
}

/// Calendars or Reminders not allowed yet: one line and the button that fixes it.
private struct AccessPrompt: View {
    let text: String
    let button: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .font(.system(size: 11))
                .foregroundColor(TodayStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            TodayStyle.capsuleButton(button, filled: true, action: action)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Weather line

/// Today's weather for the city set in Settings (Open-Meteo through WeatherSource, cached
/// 15 min). Nothing is fetched until a city is set.
@MainActor
final class TodayWeather: ObservableObject {
    static let shared = TodayWeather()
    static let cityKey = "todayWeatherCity"

    @Published private(set) var weather: VoiceSnapshot.Weather?
    @Published private(set) var failed = false
    private var lastFetch: Date?
    private var lastCity = ""

    static var city: String {
        let own = UserDefaults.standard.string(forKey: cityKey) ?? ""
        return own.isEmpty ? VoiceSettings.weatherCity : own
    }

    static func setCity(_ city: String) {
        UserDefaults.standard.set(city.trimmingCharacters(in: .whitespacesAndNewlines), forKey: cityKey)
        shared.refresh(force: true)
    }

    func refresh(force: Bool = false) {
        let city = Self.city
        guard !city.isEmpty else { weather = nil; failed = false; return }
        if !force, city == lastCity, let last = lastFetch, Date().timeIntervalSince(last) < 900 { return }
        lastFetch = Date()
        lastCity = city
        Task { @MainActor in
            let w = await WeatherSource.shared.forecast(city: city, tomorrow: false, french: false)
            self.weather = w
            self.failed = (w == nil)
            appendAppLog("calendar.log", w == nil ? "weather failed for \(escapedForLog(city))"
                                                  : "weather \(escapedForLog(w!.city)) code \(w!.code)")
        }
    }
}

/// Today's weather: the pixel scene with the temperature on it. A tap on it changes the city,
/// right here in the notch.
private struct WeatherLine: View {
    let date: Date
    @ObservedObject private var weather = TodayWeather.shared
    @State private var editing = false
    @State private var cityDraft = ""
    @FocusState private var cityFocused: Bool

    /// Debug: `defaults write app.bobi.mac todayWeatherDemoCode -int 63` shows rain.
    private var demoCode: Int? { UserDefaults.standard.object(forKey: "todayWeatherDemoCode") as? Int }

    var body: some View {
        if editing || (TodayWeather.city.isEmpty && weather.weather == nil) {
            HStack {
                dateText(shadow: false)
                Spacer(minLength: 4)
                cityField
            }
            .frame(height: 30)
        } else if let w = weather.weather {
            let code = demoCode ?? w.code
            let kind = WeatherKind(code: code)
            let hour = Calendar.current.component(.hour, from: Date())
            let night = hour < 6 || hour >= 19
            // The whole width: the scene, the date on its left, the temperature on its right.
            Button { startEditing() } label: {
                ZStack {
                    WeatherScene(kind: kind, night: night, wind: w.wind ?? 0)
                    HStack(alignment: .center, spacing: 6) {
                        dateText(shadow: true)
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 0) {
                            if let now = w.nowTemp {
                                Text(verbatim: "\(now)°")
                                    .font(.system(size: 17, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundColor(.white)
                            }
                            Text(verbatim: "\(w.min)°/\(w.max)° · \(w.city)")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(.white.opacity(0.9))
                                .lineLimit(1)
                        }
                    }
                    .shadow(color: .black.opacity(0.7), radius: 2, x: 0, y: 1)
                    .padding(.horizontal, 10)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(helpText(w, kind: kind))
        } else {
            HStack {
                dateText(shadow: false)
                Spacer(minLength: 4)
            Button { startEditing() } label: {
                Label(weather.failed ? String(localized: "today.weatherFailed", defaultValue: "No weather for this city — tap to change")
                                     : String(localized: "today.weatherLoading", defaultValue: "Loading weather…"),
                      systemImage: "cloud.sun")
                    .font(.system(size: 10))
                    .foregroundColor(TodayStyle.faint)
            }
            .buttonStyle(.plain)
            }
            .frame(height: 30)
        }
    }

    private func dateText(shadow: Bool) -> some View {
        Text(TodayStyle.dayLabel(date))
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(shadow ? .white : TodayStyle.text)
    }

    private var cityField: some View {
        HStack(spacing: 5) {
            Image(systemName: "location.fill")
                .font(.system(size: 9))
                .foregroundColor(TodayStyle.accent)
            TextField(String(localized: "today.cityPlaceholder", defaultValue: "e.g. Shanghai"), text: $cityDraft)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
                .frame(width: 110)
                .focused($cityFocused)
                .onSubmit(save)
            Button(String(localized: "today.saveCity", defaultValue: "Save"), action: save)
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(TodayStyle.accent)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.07)))
        .help(String(localized: "today.setCity", defaultValue: "Set a city for the weather"))
        .onAppear { cityDraft = TodayWeather.city }
    }

    private func startEditing() {
        cityDraft = TodayWeather.city
        editing = true
        cityFocused = true
    }

    private func save() {
        let city = cityDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !city.isEmpty else { editing = false; return }
        TodayWeather.setCity(city)
        editing = false
    }

    private func helpText(_ w: VoiceSnapshot.Weather, kind: WeatherKind) -> String {
        var parts = [w.city]
        if let rain = w.rainChance { parts.append(String(format: String(localized: "today.rainChance", defaultValue: "Rain %d%%"), rain)) }
        if let wind = w.wind { parts.append("\(wind) km/h") }
        parts.append(String(localized: "today.weatherSource", defaultValue: "Weather: Open-Meteo"))
        parts.append(String(localized: "today.tapToChange", defaultValue: "Tap to change the city"))
        return parts.joined(separator: " · ")
    }
}

// MARK: - Today

/// Header tab ☀︎: the date and weather, today's meetings (Join), and today's to-dos from
/// Reminders (add, tick). Opens by itself before a meeting (CalendarController.surface).
struct TodayView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var calendar = CalendarController.shared
    @Environment(\.islandViewActive) private var active

    var body: some View {
        ZStack(alignment: .topLeading) {
            CardBackground(wash: nil)
            TimelineView(.periodic(from: .now, by: 15)) { timeline in
                content(at: timeline.date)
            }
            .padding(.leading, 98)
            .padding(.trailing, 14)
            .padding(.top, 8)
            .padding(.bottom, 8)
        }
        // Every island view stays mounted; ask and load only when Today is the one shown.
        .task(id: active) {
            guard active else { return }
            calendar.requestAccess()
            calendar.reload()
            TodayWeather.shared.refresh()
        }
    }

    private func content(at date: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            WeatherLine(date: date)
            UnreadChips()
            HStack(alignment: .top, spacing: 12) {
                meetings(at: date)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                Rectangle().fill(Color.white.opacity(0.06)).frame(width: 1)
                TodoColumn()
                    .frame(width: 220, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func meetings(at date: Date) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            TodayStyle.sectionTitle(String(localized: "today.meetings", defaultValue: "Meetings"))
            switch calendar.access {
            case .unknown:
                AccessPrompt(text: String(localized: "calendar.askAccess", defaultValue: "Show your next meetings and remind you before they start."),
                             button: String(localized: "calendar.allow", defaultValue: "Allow access")) { calendar.requestAccess() }
            case .denied:
                AccessPrompt(text: String(localized: "calendar.denied", defaultValue: "Calendar access is off. Turn it on in System Settings → Privacy."),
                             button: String(localized: "calendar.openSettings", defaultValue: "Open Settings")) { calendar.openPrivacySettings() }
            case .granted:
                let agenda = calendar.agenda(at: date)
                let focus = calendar.focus(at: date)
                if let focus { FocusMeeting(item: focus, date: date) }
                let rest = agenda.filter { $0.id != focus?.id }
                if focus == nil && rest.isEmpty {
                    Text(String(localized: "calendar.free", defaultValue: "No more events today"))
                        .font(.system(size: 11))
                        .foregroundColor(TodayStyle.faint)
                        .padding(.top, 4)
                } else if !rest.isEmpty {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(rest) { EventRow(item: $0) }
                        }
                    }
                }
            }
        }
    }
}

/// The meeting that matters now: title, countdown, Join (or Open when it has no call link).
private struct FocusMeeting: View {
    let item: CalendarItem
    let date: Date
    private var calendar: CalendarController { CalendarController.shared }

    var body: some View {
        let soon = !item.isOngoing(at: date) && CalendarEngine.minutesUntil(item.start, now: date) <= 10
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 1).fill(Color(hex: item.calendarColor)).frame(width: 3, height: 13)
                    Text(verbatim: item.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(TodayStyle.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                HStack(spacing: 6) {
                    Text(verbatim: CalendarController.relative(item, at: date))
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(soon ? TodayStyle.accent : TodayStyle.body)
                        .fixedSize()
                    Text(verbatim: "\(CalendarController.time(item.start))–\(CalendarController.time(item.end))")
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundColor(TodayStyle.muted)
                        .fixedSize()
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            if item.meetingURL != nil {
                TodayStyle.capsuleButton(String(localized: "calendar.join", defaultValue: "Join"), filled: true) { calendar.join(item) }
            } else {
                TodayStyle.capsuleButton(String(localized: "calendar.open", defaultValue: "Open"), filled: false) { calendar.openInCalendar(item) }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(soon ? TodayStyle.accent.opacity(0.10) : TodayStyle.row))
    }
}

/// One event in a list: time, title, a camera when it has a call link. A tap joins or opens it.
private struct EventRow: View {
    let item: CalendarItem
    @State private var hovered = false

    var body: some View {
        Button {
            if item.meetingURL != nil { CalendarController.shared.join(item) }
            else { CalendarController.shared.openInCalendar(item) }
        } label: {
            HStack(spacing: 6) {
                Circle().fill(Color(hex: item.calendarColor)).frame(width: 5, height: 5)
                Text(verbatim: item.isAllDay ? String(localized: "calendar.allDay", defaultValue: "All day")
                                             : CalendarController.time(item.start))
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundColor(TodayStyle.muted)
                    .frame(width: 40, alignment: .leading)
                Text(verbatim: item.title)
                    .font(.system(size: 11))
                    .foregroundColor(TodayStyle.body)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 2)
                if item.meetingURL != nil {
                    Image(systemName: "video.fill")
                        .font(.system(size: 8))
                        .foregroundColor(TodayStyle.accent.opacity(0.9))
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(hovered ? Color.white.opacity(0.08) : TodayStyle.row))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

// MARK: - Unread messages

/// "● WeChat 3  ● DingTalk 12" under the weather; a tap opens the app. Only while some are unread.
private struct UnreadChips: View {
    @ObservedObject private var messages = MessageBadges.shared

    var body: some View {
        let unread = messages.unreadApps
        if !unread.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 9))
                    .foregroundColor(TodayStyle.faint)
                ForEach(unread, id: \.app.id) { item in
                    Button { messages.open(item.app) } label: {
                        HStack(spacing: 4) {
                            Circle().fill(Color(hex: item.app.color)).frame(width: 6, height: 6)
                            Text(verbatim: MessageBadges.displayName(item.app))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(TodayStyle.body)
                            Text(verbatim: MessageBadgeEngine.label(item.count))
                                .font(.system(size: 10, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(.white)
                                .padding(.horizontal, 5)
                                .background(Capsule().fill(Color(hex: item.app.color)))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - To-dos

private struct TodoColumn: View {
    @ObservedObject private var calendar = CalendarController.shared
    @State private var draft = ""
    @FocusState private var focused: Bool
    /// The clock button: a time picked by hand, which wins over one typed in the text.
    @State private var picking = false
    @State private var pickedTime = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var usePicked = false

    private var picked: (hour: Int, minute: Int)? {
        guard usePicked else { return nil }
        let c = Calendar.current.dateComponents([.hour, .minute], from: pickedTime)
        return (c.hour ?? 9, c.minute ?? 0)
    }

    /// What the field understood, shown while typing: "明天 9:30", "15:00".
    private var preview: String? {
        let p = CalendarEngine.parseTodo(draft)
        let comps = CalendarController.due(for: p, picked: picked)
        var parts: [String] = []
        if p.dayOffset == 1 { parts.append(String(localized: "today.tomorrow", defaultValue: "Tomorrow")) }
        if p.dayOffset == 2 { parts.append(String(localized: "today.dayAfter", defaultValue: "In 2 days")) }
        if comps.hour != nil, let d = Calendar.current.date(from: comps) {
            parts.append(CalendarController.time(d))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                TodayStyle.sectionTitle(String(localized: "today.todos", defaultValue: "To-dos"))
                Spacer()
                if calendar.todoAccess == .granted {
                    let open = calendar.todos.filter { !$0.isCompleted }.count
                    Text(verbatim: "\(open)")
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(TodayStyle.muted)
                    Button { calendar.openReminders() } label: {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 8, weight: .medium))
                            .foregroundColor(TodayStyle.faint)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "today.openReminders", defaultValue: "Open Reminders"))
                }
            }
            switch calendar.todoAccess {
            case .unknown:
                AccessPrompt(text: String(localized: "today.askReminders", defaultValue: "Keep today's to-dos here, in sync with Reminders on your iPhone."),
                             button: String(localized: "calendar.allow", defaultValue: "Allow access")) { calendar.requestAccess() }
            case .denied:
                AccessPrompt(text: String(localized: "today.remindersDenied", defaultValue: "Reminders access is off. Turn it on in System Settings → Privacy."),
                             button: String(localized: "calendar.openSettings", defaultValue: "Open Settings")) { calendar.openPrivacySettings(reminders: true) }
            case .granted:
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(draft.isEmpty ? TodayStyle.faint : TodayStyle.accent)
                    TextField(String(localized: "today.addTodo", defaultValue: "Add a to-do… e.g. 3pm report"), text: $draft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .focused($focused)
                        .onSubmit(add)
                    if let preview, !draft.isEmpty || usePicked {
                        Text(verbatim: preview)
                            .font(.system(size: 9, weight: .semibold))
                            .monospacedDigit()
                            .foregroundColor(TodayStyle.accent)
                            .fixedSize()
                    }
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { picking.toggle() }
                        if picking { usePicked = true }
                    } label: {
                        Image(systemName: usePicked ? "clock.fill" : "clock")
                            .font(.system(size: 11))
                            .foregroundColor(usePicked ? TodayStyle.accent : TodayStyle.faint)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "today.pickTime", defaultValue: "Pick a time"))
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.07)))
                .simultaneousGesture(TapGesture().onEnded { focused = true })
                if picking {
                    HStack(spacing: 6) {
                        DatePicker("", selection: $pickedTime, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .datePickerStyle(.stepperField)
                            .controlSize(.small)
                        Button(String(localized: "today.noTime", defaultValue: "No time")) {
                            usePicked = false
                            withAnimation(.easeOut(duration: 0.15)) { picking = false }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .foregroundColor(TodayStyle.muted)
                        Spacer()
                        Button(String(localized: "today.done", defaultValue: "Done")) {
                            withAnimation(.easeOut(duration: 0.15)) { picking = false }
                            focused = true
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(TodayStyle.accent)
                    }
                }
                if calendar.todos.isEmpty {
                    Text(String(localized: "today.noTodos", defaultValue: "Nothing to do today"))
                        .font(.system(size: 11))
                        .foregroundColor(TodayStyle.faint)
                        .padding(.top, 2)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(calendar.todos) { TodoRow(item: $0) }
                        }
                    }
                }
            }
        }
    }

    private func add() {
        calendar.addTodo(draft, picked: picked)
        draft = ""
        usePicked = false
        picking = false
        focused = true
    }
}

private struct TodoRow: View {
    let item: TodoItem
    @State private var hovered = false

    var body: some View {
        let overdue = item.isOverdue(at: Date())
        Button { CalendarController.shared.toggleTodo(item) } label: {
            HStack(spacing: 6) {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 12))
                    .foregroundColor(item.isCompleted ? Color(hex: "#34D399") : Color(hex: item.listColor))
                Text(verbatim: item.title)
                    .font(.system(size: 11))
                    .strikethrough(item.isCompleted, color: TodayStyle.faint)
                    .foregroundColor(item.isCompleted ? TodayStyle.faint : TodayStyle.body)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 2)
                if item.hasTime, let due = item.due, !item.isCompleted {
                    Text(verbatim: CalendarController.time(due))
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                        .foregroundColor(overdue ? TodayStyle.accent : TodayStyle.muted)
                } else if overdue {
                    Text(String(localized: "today.overdue", defaultValue: "Overdue"))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(TodayStyle.accent)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(hovered ? Color.white.opacity(0.08) : TodayStyle.row))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

// MARK: - Calendar tab

/// Header tab 📅: the month, a dot on days with events; the chosen day's events beside it.
struct CalendarMonthView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var calendar = CalendarController.shared
    @Environment(\.islandViewActive) private var active
    @State private var month = Date()
    @State private var selected = Date()
    @State private var monthItems: [CalendarItem] = []

    private var cal: Calendar { Calendar.current }

    var body: some View {
        ZStack(alignment: .topLeading) {
            CardBackground(wash: nil)
            Group {
                if calendar.access == .granted {
                    // Month and day side by side, as tall as the month, centred in the card
                    // so they sit level with Bobi.
                    HStack(alignment: .top, spacing: 14) {
                        grid.frame(width: 196)
                        Rectangle().fill(Color.white.opacity(0.06)).frame(width: 1)
                        dayColumn.frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .frame(height: gridHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else if calendar.access == .denied {
                    AccessPrompt(text: String(localized: "calendar.denied", defaultValue: "Calendar access is off. Turn it on in System Settings → Privacy."),
                                 button: String(localized: "calendar.openSettings", defaultValue: "Open Settings")) { calendar.openPrivacySettings() }
                } else {
                    AccessPrompt(text: String(localized: "calendar.askAccess", defaultValue: "Show your next meetings and remind you before they start."),
                                 button: String(localized: "calendar.allow", defaultValue: "Allow access")) { calendar.requestAccess() }
                }
            }
            .padding(.leading, 98)
            .padding(.trailing, 14)
            .padding(.top, 8)
            .padding(.bottom, 8)
        }
        .onChange(of: active) { _, isActive in
            guard isActive else { return }
            calendar.requestAccess()
            month = Date(); selected = Date()
            load()
        }
        .onChange(of: month) { _, _ in load() }
        .onChange(of: calendar.items) { _, _ in load() }
        .onChange(of: calendar.access) { _, _ in load() }
    }

    private func load() {
        let days = CalendarEngine.monthGrid(for: month)
        guard let first = days.first, let last = days.last,
              let end = cal.date(byAdding: .day, value: 1, to: last) else { monthItems = []; return }
        monthItems = calendar.events(from: first, to: end)
    }

    private var monthTitle: String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("yMMMM")
        return f.string(from: month)
    }

    private var weekdaySymbols: [String] {
        let s = cal.veryShortStandaloneWeekdaySymbols
        let i = cal.firstWeekday - 1
        return Array(s[i...] + s[..<i])
    }

    /// Month title, weekday letters and the weeks (5 or 6 rows).
    private var gridHeight: CGFloat {
        let rows = CGFloat(CalendarEngine.monthGrid(for: month).count / 7)
        return 18 + 4 + 13 + rows * (Self.cellHeight + 2)
    }

    private static let cellHeight: CGFloat = 22

    private var grid: some View {
        let days = CalendarEngine.monthGrid(for: month)
        let busy = Set(monthItems.flatMap { item -> [Date] in
            days.filter { day in !CalendarEngine.events(on: day, in: [item]).isEmpty }
        }.map { cal.startOfDay(for: $0) })
        let cols = Array(repeating: GridItem(.fixed(26), spacing: 2), count: 7)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(verbatim: monthTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(TodayStyle.text)
                Spacer()
                chevron("chevron.left") { shiftMonth(-1) }
                Button {
                    month = Date(); selected = Date()
                } label: {
                    Text(String(localized: "calendar.today", defaultValue: "Today"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(TodayStyle.muted)
                }
                .buttonStyle(.plain)
                chevron("chevron.right") { shiftMonth(1) }
            }
            LazyVGrid(columns: cols, spacing: 2) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, s in
                    Text(verbatim: s)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(TodayStyle.faint)
                        .frame(height: 13)
                }
                ForEach(days, id: \.self) { day in
                    dayCell(day, busy: busy.contains(cal.startOfDay(for: day)))
                }
            }
        }
    }

    private func chevron(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(TodayStyle.muted)
                .frame(width: 18, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func shiftMonth(_ n: Int) {
        if let m = cal.date(byAdding: .month, value: n, to: month) { month = m }
    }

    private func dayCell(_ day: Date, busy: Bool) -> some View {
        let inMonth = cal.isDate(day, equalTo: month, toGranularity: .month)
        let isToday = cal.isDateInToday(day)
        let isSelected = cal.isDate(day, inSameDayAs: selected)
        return Button { selected = day } label: {
            VStack(spacing: 1) {
                Text(verbatim: "\(cal.component(.day, from: day))")
                    .font(.system(size: 10, weight: isToday ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundColor(isSelected ? Color(hex: "#1A0607")
                                     : isToday ? TodayStyle.accent
                                     : inMonth ? TodayStyle.body : TodayStyle.faint.opacity(0.6))
                Circle()
                    .fill(busy ? (isSelected ? Color(hex: "#1A0607") : TodayStyle.accent) : Color.clear)
                    .frame(width: 3, height: 3)
            }
            .frame(width: 24, height: Self.cellHeight)
            .background(RoundedRectangle(cornerRadius: 5).fill(isSelected ? TodayStyle.accent : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var dayColumn: some View {
        let events = CalendarEngine.events(on: selected, in: monthItems)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(TodayStyle.dayLabel(selected))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(TodayStyle.text)
                Spacer()
                TodayStyle.capsuleButton(String(localized: "calendar.openApp", defaultValue: "Open Calendar"), filled: false) {
                    calendar.openInCalendar(day: selected)
                }
            }
            if events.isEmpty {
                Text(String(localized: "calendar.noEvents", defaultValue: "No events"))
                    .font(.system(size: 11))
                    .foregroundColor(TodayStyle.faint)
                    .padding(.top, 4)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(events) { EventRow(item: $0) }
                    }
                }
            }
        }
    }
}

// MARK: - Compact countdown

/// The compact island's right ear, whichever is most pressing:
///   1. "📅 12′" within the hour before a meeting;
///   2. unread chat messages, "💬 15", in the colour of the app with the most (MessageBadges);
///   3. the mini Bobis of other sessions (as before);
///   4. today's weather, "☁︎ 26°", the rest of the time.
/// Checked twice a minute, and only while the island is compact (not in the tree when hidden).
/// No animation here: it is on screen all day.
struct CompactRightEar: View {
    @ObservedObject var state: AppState
    @ObservedObject private var calendar = CalendarController.shared
    @ObservedObject private var weather = TodayWeather.shared
    @ObservedObject private var messages = MessageBadges.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            Group {
                let unread = messages.summary
                if let label = calendar.compactLabel(at: timeline.date) {
                    ear(symbol: "calendar", text: label, color: TodayStyle.accent)
                        .help(calendar.summary(at: timeline.date) ?? "")
                } else if unread.total > 0 {
                    let color = unread.top.flatMap { id in MessageBadgeEngine.apps.first { $0.id == id }?.color } ?? "#07C160"
                    ear(symbol: "bubble.left.fill", text: MessageBadgeEngine.label(unread.total), color: Color(hex: color))
                        .help(messages.unreadApps.map { "\(MessageBadges.displayName($0.app)) \($0.count)" }.joined(separator: " · "))
                } else if !state.gridSlots.isEmpty {
                    CompactMiniGrid(state: state)
                } else if let w = weather.weather, let now = w.nowTemp {
                    let code = (UserDefaults.standard.object(forKey: "todayWeatherDemoCode") as? Int) ?? w.code
                    let hour = Calendar.current.component(.hour, from: timeline.date)
                    ear(symbol: WeatherKind(code: code).symbol(night: hour < 6 || hour >= 19),
                        text: "\(now)°", color: Color(hex: "#E5E7EB"), multicolor: true)
                        .help("\(w.city) \(w.min)°/\(w.max)°")
                } else {
                    CompactMiniGrid(state: state)
                }
            }
            // Every 15 min while compact: the weather stays fresh (cached, one request at most).
            .task(id: Int(timeline.date.timeIntervalSince1970 / 900)) { weather.refresh() }
        }
    }

    private func ear(symbol: String, text: String, color: Color, multicolor: Bool = false) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .symbolRenderingMode(multicolor ? .multicolor : .monochrome)
                .font(.system(size: 10, weight: .semibold))
            Text(verbatim: text)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
        }
        .foregroundColor(color)
        .fixedSize()
        .frame(width: 28, height: 28)
    }
}

// MARK: - Settings

/// Settings → Integrations: meeting reminders and the weather city for Today.
struct CalendarSettingsSection: View {
    @State private var enabled = CalendarController.remindersEnabled
    @State private var leads: Set<Int> = Set(CalendarController.leads)
    @State private var city = TodayWeather.city
    @ObservedObject private var calendar = CalendarController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(TodayStyle.accent).frame(width: 8, height: 8)
                Text(String(localized: "today.settingsTitle", defaultValue: "Today & Calendar"))
                    .font(.system(size: 12, weight: .semibold))
                if calendar.access == .denied {
                    Button(String(localized: "calendar.openSettings", defaultValue: "Open Settings")) {
                        calendar.openPrivacySettings()
                    }
                    .controlSize(.small)
                }
            }
            Toggle(String(localized: "calendar.remindToggle", defaultValue: "Open the notch before meetings"), isOn: $enabled)
                .font(.system(size: 11))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .onChange(of: enabled) { _, on in CalendarController.setRemindersEnabled(on) }
            if enabled {
                HStack(spacing: 6) {
                    Text(String(localized: "calendar.remindMe", defaultValue: "Remind me"))
                        .font(.system(size: 11))
                    ForEach(CalendarController.leadChoices, id: \.self) { lead in
                        let on = leads.contains(lead)
                        Button {
                            if on { leads.remove(lead) } else { leads.insert(lead) }
                            CalendarController.setLeads(Array(leads))
                        } label: {
                            Text(lead == 0 ? String(localized: "calendar.atStart", defaultValue: "At start")
                                           : String(format: String(localized: "calendar.leadMinutes", defaultValue: "%d min"), lead))
                                .font(.system(size: 10, weight: .medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(on ? TodayStyle.accent.opacity(0.85) : Color.primary.opacity(0.07)))
                                .foregroundColor(on ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack(spacing: 6) {
                Text(String(localized: "today.weatherCity", defaultValue: "Weather city"))
                    .font(.system(size: 11))
                TextField(String(localized: "today.cityPlaceholder", defaultValue: "e.g. Shanghai"), text: $city)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                    .frame(width: 140)
                    .onSubmit { TodayWeather.setCity(city) }
                Button(String(localized: "today.saveCity", defaultValue: "Save")) { TodayWeather.setCity(city) }
                    .controlSize(.small)
            }
            Text(String(localized: "calendar.hint", defaultValue: "Reads the calendars and reminders of this Mac (iCloud, Google, Exchange…). Nothing leaves your Mac, except the city name sent to Open-Meteo for the weather."))
                .font(.system(size: 10))
                .foregroundColor(TodayStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
// MARK: - Messages settings

/// Settings → Integrations: which chat apps' unread counts the island shows.
struct MessageSettingsSection: View {
    @ObservedObject private var messages = MessageBadges.shared
    @State private var enabled = MessageBadges.enabled
    @State private var sound = MessageBadges.sound
    @State private var watched = MessageBadges.watched
    private let installed = MessageBadges.installedApps

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(Color(hex: "#07C160")).frame(width: 8, height: 8)
                Text(String(localized: "messages.settingsTitle", defaultValue: "Chat unread counts"))
                    .font(.system(size: 12, weight: .semibold))
            }
            Toggle(String(localized: "messages.toggle", defaultValue: "Show unread messages in the notch"), isOn: $enabled)
                .font(.system(size: 11))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .onChange(of: enabled) { _, on in MessageBadges.setEnabled(on) }
            if enabled {
                if !messages.trusted {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundColor(Color(hex: "#F5A524"))
                        Text(String(localized: "messages.needsAccessibility", defaultValue: "Needs Accessibility, to read the badges on the Dock."))
                            .font(.system(size: 10))
                        Button(String(localized: "messages.allow", defaultValue: "Allow…")) { messages.requestTrust() }
                            .controlSize(.small)
                    }
                }
                HStack(spacing: 6) {
                    ForEach(installed) { app in
                        let on = watched.contains(app.id)
                        Button {
                            if on { watched.remove(app.id) } else { watched.insert(app.id) }
                            MessageBadges.setWatched(watched)
                        } label: {
                            Text(verbatim: MessageBadges.displayName(app))
                                .font(.system(size: 10, weight: .medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(on ? Color(hex: app.color).opacity(0.85) : Color.primary.opacity(0.07)))
                                .foregroundColor(on ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Toggle(String(localized: "messages.sound", defaultValue: "Play a sound for a new message"), isOn: $sound)
                    .font(.system(size: 11))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .onChange(of: sound) { _, on in MessageBadges.setSound(on) }
                Text(String(localized: "messages.hint", defaultValue: "Reads only the number on each app's Dock icon, never your messages. In System Settings → Notifications → the app, keep \"Badge app icon\" on; you can set the alert style to None and turn the sound off, the notch tells you instead."))
                    .font(.system(size: 10))
                    .foregroundColor(TodayStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
