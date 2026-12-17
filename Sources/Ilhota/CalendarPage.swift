import SwiftUI

/// Calendar page: today on the left, the following days on the right. The middle of
/// the first 32 pt stays empty because the physical notch covers it.
struct CalendarPage: View {
    @ObservedObject var calendar: CalendarController

    private var today: [UpcomingEvent] { calendar.events.filter { Calendar.current.isDateInToday($0.start) || $0.start < Date() } }

    /// Right column: whatever is left of today, then the next days, as far as it fits.
    private var days: [(label: String, events: [UpcomingEvent])] {
        let first = today.first?.id
        var out: [(label: String, events: [UpcomingEvent])] = []
        var room: CGFloat = 138
        for e in calendar.events where e.id != first {
            let label = dayLabel(e)
            let isNew = out.last?.label != label
            let height = (e.meeting == nil ? 28.0 : 40.0) + (isNew ? 26 : 4)
            guard room >= height else { break }
            room -= height
            if isNew { out.append((label, [e])) } else { out[out.count - 1].events.append(e) }
        }
        return out
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Date.now, format: .dateTime.weekday(.abbreviated))
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(Color(nsColor: .systemPink))
                    .frame(height: 13)
                Text(Date.now, format: .dateTime.day())
                    .font(.system(size: 34, weight: .light))
                    .frame(height: 34)
                Spacer(minLength: 0)
                Group {
                    if !calendar.hasAccess {
                        Button("Permitir Calendário") { calendar.requestAccess() }
                            .buttonStyle(.plain).foregroundStyle(.blue)
                    } else if let e = today.first {
                        EventCard(event: e, action: calendar.openCalendarApp)
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sem mais eventos hoje").foregroundStyle(.white.opacity(0.5))
                            Text("Seu dia está livre").foregroundStyle(.white.opacity(0.28))
                        }
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .frame(height: 42, alignment: .top)
                .padding(.bottom, 40)
            }
            .frame(width: 146, alignment: .leading)

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 7) {
                ForEach(days, id: \.label) { day in
                    Text(day.label)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(height: 13)
                    VStack(spacing: 4) {
                        ForEach(day.events) { EventCard(event: $0, action: calendar.openCalendarApp) }
                    }
                }
            }
            .frame(width: 146, alignment: .topTrailing)
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .frame(width: Metrics.openSize.width, height: Metrics.openSize.height, alignment: .top)
    }

    private func dayLabel(_ e: UpcomingEvent) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(e.start) { return "HOJE" }
        if cal.isDateInTomorrow(e.start) { return "AMANHÃ" }
        return e.start.formatted(.dateTime.weekday(.abbreviated).day()).uppercased()
    }
}

struct EventCard: View {
    let event: UpcomingEvent
    let action: () -> Void

    var body: some View {
        let color = Color(nsColor: event.color)
        Button(action: action) {
            HStack(spacing: 4) {
                Capsule().fill(color).frame(width: 2.5)
                VStack(alignment: .leading, spacing: 0) {
                    Text(event.title).fontWeight(.semibold).foregroundStyle(color)
                    if let meeting = event.meeting {
                        Label(meeting, systemImage: "video.fill").labelStyle(TightLabel())
                            .foregroundStyle(color.opacity(0.7))
                    }
                    Text("\(time(event.start)) – \(time(event.end))").foregroundStyle(color.opacity(0.7))
                }
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(4)
            .frame(height: event.meeting == nil ? 28 : 40)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(color.opacity(0.15)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon.font(.system(size: 8)); configuration.title }
    }
}
