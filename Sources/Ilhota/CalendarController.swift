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

@MainActor
final class CalendarController: ObservableObject {
    @Published private(set) var events: [UpcomingEvent] = []
    @Published private(set) var hasAccess = false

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

    func reload() {
        guard hasAccess else { events = []; return }
        let now = Date()
        let end = Calendar.current.date(byAdding: .day, value: 7, to: Calendar.current.startOfDay(for: now))!
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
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
