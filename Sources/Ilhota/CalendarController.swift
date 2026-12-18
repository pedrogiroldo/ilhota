import AppKit
import EventKit

struct UpcomingEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: NSColor
    let meeting: String?
}

/// A calendar the user can show or hide on the island.
struct CalendarInfo: Identifiable, Equatable {
    let id: String
    let title: String
    let account: String
    let color: NSColor
}

@MainActor
final class CalendarController: ObservableObject {
    @Published private(set) var events: [UpcomingEvent] = []
    @Published private(set) var hasAccess = false
    /// Every event calendar on this Mac, sorted by account and then by name.
    @Published private(set) var calendars: [CalendarInfo] = []
    /// Calendars switched off in Settings. Stored as hidden (not shown) so new calendars appear by default.
    @Published private(set) var hiddenCalendars = Set(Prefs.calendarHidden.value)

    /// Event being announced, and the moment the announcement refers to.
    @Published private(set) var announced: UpcomingEvent?
    var onAnnounce: (() -> Void)?
    private var announcedKeys: Set<String> = []

    private let store = EKEventStore()
    private var timer: Timer?

    func start() {
        hasAccess = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined { requestAccess() }
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        reload()
    }

    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] granted, _ in
            DispatchQueue.main.async {
                self?.hasAccess = granted
                self?.reload()
            }
        }
    }

    func isShown(_ calendar: CalendarInfo) -> Bool { !hiddenCalendars.contains(calendar.id) }

    func setShown(_ shown: Bool, _ calendar: CalendarInfo) {
        if shown { hiddenCalendars.remove(calendar.id) } else { hiddenCalendars.insert(calendar.id) }
        UserDefaults.standard.set(hiddenCalendars.sorted(), forKey: Prefs.calendarHidden.key)
        reload()
    }

    func reload() {
        guard hasAccess else { events = []; calendars = []; return }
        let all = store.calendars(for: .event)
        let infos = all.map { (c: EKCalendar) -> CalendarInfo in
            CalendarInfo(id: c.calendarIdentifier, title: c.title,
                         account: c.source?.title ?? "", color: c.color ?? .systemBlue)
        }
        .sorted(by: Self.calendarOrder)
        if infos != calendars { calendars = infos }

        let visible = all.filter { !hiddenCalendars.contains($0.calendarIdentifier) }
        guard !visible.isEmpty else {
            if !events.isEmpty { events = [] }
            return
        }
        let now = Date()
        let end = Calendar.current.date(byAdding: .day, value: 7, to: Calendar.current.startOfDay(for: now))!
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: visible)
        let upcoming = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(8)
            .map { e -> UpcomingEvent in
                UpcomingEvent(id: e.calendarItemIdentifier + "\(e.startDate.timeIntervalSince1970)",
                              title: e.title ?? "Sem título", start: e.startDate, end: e.endDate,
                              isAllDay: e.isAllDay, color: e.calendar.color ?? .systemBlue,
                              meeting: Self.meetingName(e))
            }
        if upcoming != events { events = upcoming }
        announceIfDue(now)
    }

    private func announceIfDue(_ now: Date) {
        guard Prefs.calendar.value else { return }
        for e in events {
            let wait = e.start.timeIntervalSince(now)
            let key: String
            if wait > 0, wait <= Prefs.calendarLead.value * 60, Prefs.calendarBefore.value {
                key = "before " + e.id
            } else if wait <= 0, wait > -60, Prefs.calendarStart.value {
                key = "start " + e.id
            } else { continue }
            guard announcedKeys.insert(key).inserted else { continue }
            announced = e
            onAnnounce?()
            return
        }
    }

    /// Debug: announces the next event.
    /// Demo agenda for screenshots, so they never show the real calendar.
    func loadDemo() {
        let day = Calendar.current.startOfDay(for: Date())
        func at(_ d: Int, _ h: Int, _ m: Int) -> Date { day.addingTimeInterval(Double(d * 86400 + h * 3600 + m * 60)) }
        hasAccess = true
        events = [
            UpcomingEvent(id: "1", title: "Café com o time", start: Date().addingTimeInterval(9 * 60),
                          end: Date().addingTimeInterval(39 * 60), isAllDay: false, color: .systemOrange, meeting: "Google Meet"),
            UpcomingEvent(id: "2", title: "Academia", start: at(0, 19, 0), end: at(0, 20, 0),
                          isAllDay: false, color: .systemGreen, meeting: nil),
            UpcomingEvent(id: "3", title: "Revisão do projeto", start: at(1, 10, 0), end: at(1, 11, 0),
                          isAllDay: false, color: .systemTeal, meeting: "Zoom"),
            UpcomingEvent(id: "4", title: "Almoço de família", start: at(1, 12, 30), end: at(1, 14, 0),
                          isAllDay: false, color: .systemPink, meeting: nil),
        ]
    }

    func preview() { announced = events.first { $0.start > Date() } ?? events.first }


    private static func calendarOrder(_ a: CalendarInfo, _ b: CalendarInfo) -> Bool {
        if a.account != b.account { return a.account.localizedStandardCompare(b.account) == .orderedAscending }
        return a.title.localizedStandardCompare(b.title) == .orderedAscending
    }

    private static func meetingName(_ e: EKEvent) -> String? {
        let text = [e.url?.absoluteString, e.location, e.notes].compactMap { $0 }.joined(separator: " ")
        if text.contains("meet.google.com") { return "Google Meet" }
        if text.contains("zoom.us") { return "Zoom" }
        if text.contains("teams.microsoft.com") || text.contains("teams.live.com") { return "Teams" }
        return nil
    }

    func openCalendarApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}
