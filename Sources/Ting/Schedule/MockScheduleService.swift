import Foundation
import TingCore

enum SchedulePreview {
    static func service(environment: [String: String] = ProcessInfo.processInfo.environment) -> (any ScheduleServing)? {
        #if DEBUG
        switch environment["TING_MOCK_CALENDAR"] {
        case "1": return MockScheduleService()
        case "week": return MockScheduleService(today: false)
        default: break
        }
        #endif
        return nil
    }

    /// Exercise Join and Open in Calendar without opening a real URL, in either schedule panel.
    static let simulateOpen: ScheduleController.OpenURL = { _ in true }
}

#if DEBUG
struct MockScheduleService: ScheduleServing {
    static let work = ScheduleCalendarInfo(id: "preview", title: "Preview Work", source: "Mock Data", colorHex: "579BFF")
    static let personal = ScheduleCalendarInfo(id: "preview-personal", title: "Preview Personal", source: "Mock Data", colorHex: "B186F4")
    let startedAt: Date

    /// `today`: a few events around now, for Join; `TING_MOCK_CALENDAR=week` leaves them out (screenshots).
    let today: Bool

    init(startedAt: Date = Date(), today: Bool = true) {
        self.startedAt = startedAt
        self.today = today
    }

    func load(from start: Date, to end: Date, calendarIDs: [String]?, meetingHosts: [ScheduleMeetingHost]) async throws -> ScheduleData {
        let now: [ScheduleEvent] = !today ? [] : [
            meeting("design-review", "Design review", starts: -120, ends: 480, rsvp: .accepted),
            meeting("workshop", "Workshop", starts: -120, ends: 900, calendar: Self.personal, rsvp: .tentative),
            meeting("team-sync", "Team sync", starts: 600, ends: 2_400, calendar: Self.personal, rsvp: .tentative, platform: nil),
            meeting("writing-block", "Writing block", starts: 600, ends: 1_800),
            meeting("planning", "Planning", starts: 4_200, ends: 6_000, rsvp: .accepted),
        ]
        let events = (now + weeks(from: start, to: end)).filter { event in
            event.start < end && event.end > start && (calendarIDs?.contains(event.calendarID) ?? true)
        }
        return ScheduleData(access: .fullAccess, calendars: [Self.work, Self.personal], events: events)
    }

    func requestAccess() async throws -> ScheduleAccess { .fullAccess }

    func extras(for event: ScheduleEvent) async -> ScheduleEventExtras? {
        guard event.calendarID == Self.work.id else { return ScheduleEventExtras() }
        let people: [(String, ScheduleEventExtras.Person.Reply)] = [
            ("Anna Nowak", .accepted), ("Marek Lis", .accepted), ("Ola Zielinska", .tentative), ("Tom Baker", .noAnswer),
            ("Ewa Kowal", .declined), ("Jan Wolny", .accepted), ("Kasia Mazur", .accepted), ("Piotr Wilk", .noAnswer),
            ("Zofia Krol", .accepted), ("Adam Sowa", .accepted), ("Iga Lipska", .accepted),
        ]
        return ScheduleEventExtras(people: people.enumerated().map { .init(name: $1.0, reply: $1.1, isOrganiser: $0 == 0) },
                                   notes: "Agenda\n" + (1...30).map { "\($0). Topic number \($0)" }.joined(separator: "\n"))
    }

    /// A plain working week for every day asked for (at most a year), so Week, Month and Year have something to show.
    private func weeks(from start: Date, to end: Date) -> [ScheduleEvent] {
        let calendar = Calendar.current
        // From a week earlier, so a trip that started before `start` still reaches into it.
        var day = calendar.startOfDay(for: start.addingTimeInterval(-7 * 86_400))
        let last = min(end, day.addingTimeInterval(400 * 86_400))
        var events: [ScheduleEvent] = []
        while day < last {
            let weekday = calendar.component(.weekday, from: day)
            let key = Int(day.timeIntervalSinceReferenceDate / 86_400)
            func add(_ title: String, _ hour: Double, _ hours: Double, calendar info: ScheduleCalendarInfo = Self.work,
                     location: String? = nil, platform: ScheduleMeetingPlatform? = .googleMeet,
                     allDay: Bool = false, days: Int = 1, rsvp: ScheduleRSVP = .accepted) {
                let from = allDay ? day : day.addingTimeInterval(hour * 3_600)
                let to = allDay ? ScheduleDates.day(days, after: day, calendar: calendar)
                    : from.addingTimeInterval(hours * 3_600)
                let url = URL(string: "https://example.invalid/\(key)-\(title)")!
                events.append(ScheduleEvent(
                    id: "week-\(key)-\(title)", calendarID: info.id, calendarTitle: info.title,
                    calendarColorHex: info.colorHex, title: title, location: location,
                    meeting: platform.map { ScheduleMeetingLink(url: url, platform: $0) },
                    start: from, end: to, isAllDay: allDay, rsvp: rsvp, calendarItemID: "week-\(key)-\(title)",
                    eventURL: url))
            }
            // Weeks alternate so no two look alike, and every fifth week has a trip or a conference.
            let week = Int(floor(Double(key + 3) / 7))
            let odd = week % 2 != 0
            switch weekday {
            case 2: add("Planning", 11, 1)
            case 3: if odd { add("Design review", 14, 1) }
                add("Gym", 18, 1, calendar: Self.personal, location: "Gym", platform: nil)
            case 4: if !odd { add("Lunch with Anna", 12.5, 1, calendar: Self.personal, location: "Cafe", platform: nil) }
                if odd { add("Interview", 15, 1, platform: .zoom, rsvp: .tentative) }
            case 5: add("1:1", 16, 0.5)
            case 6: if !odd { add("Demo", 15, 1, platform: .microsoftTeams, rsvp: .pending) }
            case 7: if odd { add("Climbing", 10, 2, calendar: Self.personal, location: "Climbing gym", platform: nil) }
            default: break
            }
            if calendar.component(.day, from: day) == 1 { add("Rent", 0, 0, calendar: Self.personal, platform: nil, allDay: true) }
            if week % 5 == 1, weekday == 3 {
                add("Release week", 0, 0, platform: nil, allDay: true, days: 3)
                add("Anna's birthday", 0, 0, calendar: Self.personal, platform: nil, allDay: true)
                add("Ola on leave", 0, 0, platform: nil, allDay: true, days: 2)
            }
            if week % 5 == 1, weekday == 4 { add("Conference", 0, 0, platform: nil, allDay: true, days: 3) }
            if week % 5 == 3, weekday == 6 { add("Trip to Kraków", 0, 0, calendar: Self.personal, platform: nil, allDay: true, days: 4) }
            if week % 5 == 4, weekday == 2 { add("Team offsite", 0, 0, platform: nil, allDay: true, days: 2) }
            day = ScheduleDates.day(1, after: day, calendar: calendar)
        }
        return events
    }

    private func meeting(_ id: String, _ title: String, starts: TimeInterval, ends: TimeInterval,
                         calendar: ScheduleCalendarInfo = Self.work, rsvp: ScheduleRSVP? = nil,
                         platform: ScheduleMeetingPlatform? = .googleMeet) -> ScheduleEvent {
        // A placeholder used only to exercise join eligibility; the preview never opens it.
        let url = URL(string: "https://example.invalid/\(id)")!
        let link = platform.map { ScheduleMeetingLink(url: url, platform: $0) }
        return ScheduleEvent(id: id, calendarID: calendar.id, calendarTitle: calendar.title,
                             calendarColorHex: calendar.colorHex, title: title, meeting: link,
                             start: startedAt.addingTimeInterval(starts), end: startedAt.addingTimeInterval(ends), rsvp: rsvp,
                             calendarItemID: "preview-\(id)", eventURL: url)
    }
}
#endif
