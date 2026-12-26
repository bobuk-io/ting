import AppKit
import EventKit
import Foundation
import TingCore

protocol ScheduleServing: Sendable {
    var mayUseCachedEvents: Bool { get }
    func load(from start: Date, to end: Date, calendarIDs: [String]?, meetingHosts: [ScheduleMeetingHost]) async throws -> ScheduleData
    func requestAccess() async throws -> ScheduleAccess
    /// Events for the month and year grids: no meeting-link search through locations and notes.
    func loadSummary(from start: Date, to end: Date, calendarIDs: [String]?) async throws -> ScheduleData
    /// People and notes of one occurrence, read when its details show.
    func extras(for event: ScheduleEvent) async -> ScheduleEventExtras?
}

extension ScheduleServing {
    var mayUseCachedEvents: Bool { true }
    func load(from start: Date, to end: Date, calendarIDs: [String]?) async throws -> ScheduleData {
        try await load(from: start, to: end, calendarIDs: calendarIDs, meetingHosts: [])
    }
    func loadSummary(from start: Date, to end: Date, calendarIDs: [String]?) async throws -> ScheduleData {
        try await load(from: start, to: end, calendarIDs: calendarIDs, meetingHosts: [])
    }
    func extras(for event: ScheduleEvent) async -> ScheduleEventExtras? { nil }
}

actor EventKitScheduleService: ScheduleServing {
    private let store = EKEventStore()

    nonisolated var mayUseCachedEvents: Bool { Self.access().canRead }

    func requestAccess() async throws -> ScheduleAccess {
        _ = try await store.requestFullAccessToEvents()
        return Self.access()
    }

    func load(from start: Date, to end: Date, calendarIDs: [String]?, meetingHosts: [ScheduleMeetingHost]) async throws -> ScheduleData {
        try load(from: start, to: end, calendarIDs: calendarIDs, meetingHosts: meetingHosts, detectMeetings: true)
    }

    func loadSummary(from start: Date, to end: Date, calendarIDs: [String]?) async throws -> ScheduleData {
        try load(from: start, to: end, calendarIDs: calendarIDs, meetingHosts: [], detectMeetings: false)
    }

    func extras(for event: ScheduleEvent) -> ScheduleEventExtras? {
        guard Self.access().canRead, let calendar = store.calendar(withIdentifier: event.calendarID) else { return nil }
        // By date, not by identifier: every occurrence of a recurring event shares that.
        let predicate = store.predicateForEvents(withStart: event.start, end: max(event.end, event.start.addingTimeInterval(1)),
                                                 calendars: [calendar])
        guard let found = store.events(matching: predicate).first(where: { Self.occurrenceID($0) == event.id }) else { return nil }
        let organizer = found.organizer?.url
        var people = (found.attendees ?? []).filter { $0.participantType != .room && $0.participantType != .resource }.map {
            ScheduleEventExtras.Person(name: Self.name(of: $0), reply: Self.reply(of: $0.participantStatus),
                                       isOrganiser: $0.url == organizer)
        }
        // The organiser first, as in Calendar.app; some servers leave them out of the attendees.
        if let index = people.firstIndex(where: { $0.isOrganiser }) {
            people.insert(people.remove(at: index), at: 0)
        } else if let organizer = found.organizer, !people.isEmpty {
            people.insert(.init(name: Self.name(of: organizer), reply: Self.reply(of: organizer.participantStatus), isOrganiser: true), at: 0)
        }
        let notes = found.notes?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        return ScheduleEventExtras(people: people, notes: notes)
    }

    private static func name(of person: EKParticipant) -> String {
        person.name?.nilIfEmpty ?? person.url.absoluteString.replacingOccurrences(of: "mailto:", with: "")
    }

    private static func reply(of status: EKParticipantStatus) -> ScheduleEventExtras.Person.Reply {
        switch status {
        case .accepted: .accepted
        case .declined: .declined
        case .tentative: .tentative
        case .delegated: .delegated
        default: .noAnswer
        }
    }

    private static func occurrenceID(_ event: EKEvent) -> String {
        "\(event.eventIdentifier ?? event.calendarItemIdentifier)-\(Int(event.startDate.timeIntervalSinceReferenceDate))"
    }

    private func load(from start: Date, to end: Date, calendarIDs: [String]?, meetingHosts: [ScheduleMeetingHost],
                      detectMeetings: Bool) throws -> ScheduleData {
        // Fast browsing cancels the reads it has overtaken; those still waiting for the actor end here.
        try Task.checkCancellation()
        let access = Self.access()
        guard access.canRead else { return ScheduleData(access: access) }
        let eventCalendars = store.calendars(for: .event)
        let calendars = eventCalendars.map(Self.calendarInfo).sorted {
            if $0.source != $1.source { return $0.source.localizedCaseInsensitiveCompare($1.source) == .orderedAscending }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        let selected: [EKCalendar]
        if let calendarIDs {
            let ids = Set(calendarIDs)
            selected = eventCalendars.filter { ids.contains($0.calendarIdentifier) }
        } else {
            selected = eventCalendars
        }
        guard !selected.isEmpty else { return ScheduleData(access: access, calendars: calendars) }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: selected)
        let events = store.events(matching: predicate)
            .filter { $0.status != .canceled }
            .map { Self.event($0, meetingHosts: meetingHosts, detectMeetings: detectMeetings) }
        return ScheduleData(access: access, calendars: calendars, events: events)
    }

    private static func access() -> ScheduleAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        case .denied: .denied
        case .writeOnly: .writeOnly
        case .fullAccess: .fullAccess
        @unknown default: .denied
        }
    }

    private static func calendarInfo(_ calendar: EKCalendar) -> ScheduleCalendarInfo {
        ScheduleCalendarInfo(id: calendar.calendarIdentifier, title: calendar.title,
                             source: calendar.source.title, colorHex: colorHex(calendar.cgColor))
    }

    static func event(_ event: EKEvent, meetingHosts: [ScheduleMeetingHost], detectMeetings: Bool = true) -> ScheduleEvent {
        let calendar = event.calendar
        let location = event.location
        let meeting = detectMeetings
            ? ScheduleMeetingDetector.find(eventURL: event.url, location: location, notes: event.notes,
                                           meetingHosts: meetingHosts)
            : nil
        let participantStatus = event.attendees?.first(where: \.isCurrentUser)?.participantStatus
        let rsvp = response(for: participantStatus)
        return ScheduleEvent(
            id: occurrenceID(event), calendarID: calendar?.calendarIdentifier ?? "",
            calendarTitle: calendar?.title ?? "Calendar",
            calendarColorHex: calendar.map { colorHex($0.cgColor) } ?? "888888",
            title: event.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Untitled event",
            location: location.map(ScheduleText.singleLine)?.nilIfEmpty, meeting: meeting, start: event.startDate, end: event.endDate,
            isAllDay: event.isAllDay, isBusy: event.availability != .free, rsvp: rsvp,
            calendarItemID: event.calendarItemIdentifier, eventURL: event.url, isDeclined: participantStatus == .declined)
    }

    static func response(for status: EKParticipantStatus?) -> ScheduleRSVP? {
        switch status {
        case .accepted: .accepted
        case .tentative: .tentative
        case .pending: .pending
        case .declined: .declined
        default: nil
        }
    }

    private static func colorHex(_ cgColor: CGColor) -> String {
        guard let color = NSColor(cgColor: cgColor)?.usingColorSpace(.sRGB) else { return "888888" }
        return String(format: "%02X%02X%02X", Int((color.redComponent * 255).rounded()),
                      Int((color.greenComponent * 255).rounded()), Int((color.blueComponent * 255).rounded()))
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// Tests and offscreen previews never touch the person's Calendar database.
struct ScheduleUnavailableService: ScheduleServing {
    func load(from start: Date, to end: Date, calendarIDs: [String]?, meetingHosts: [ScheduleMeetingHost]) async throws -> ScheduleData {
        ScheduleData(access: .notDetermined)
    }

    func requestAccess() async throws -> ScheduleAccess { .denied }
}
