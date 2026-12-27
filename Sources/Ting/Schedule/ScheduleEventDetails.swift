import BobukUI
import SwiftUI
import TingCore

/// One event's details: title, time and Join stay in place, the rest scrolls. People and notes are read for
/// this event only and go away with the view, or with the panel.
struct ScheduleEventDetails: View {
    let model: ScheduleModel
    let event: ScheduleEvent
    let onJoin: () -> Void
    @Environment(\.panelTextScale) private var scale

    /// Another event, a calendar change, H or the panel opening again asks for a new read.
    private struct ReadKey: Hashable {
        let eventID: String
        let revision: Int
        let hidden: Bool
        let openings: Int
    }

    var body: some View {
        let browser = model.browser
        let extras = browser.eventsHidden || model.openExtras?.eventID != event.id ? nil : model.openExtras
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).scaledFont(size: 14, weight: .bold).lineLimit(3)
                Text(ScheduleFormat.when(event)).scaledFont(size: ScheduleType.time).foregroundStyle(Color.tingMuted)
            }
            .padding(.leading, 11)
            .overlay(alignment: .leading) { ScheduleEdge(event: event).frame(width: 3) }
            .accessibilityElement(children: .combine)
            if let meeting = event.meeting {
                Button(action: onJoin) { Text("Join \(meeting.platform.title)").frame(maxWidth: .infinity) }
                    .buttonStyle(.tingQuiet(prominent: true))
                    .focusable(false)
            }
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 10) {
                    facts
                    if let people = extras?.people, !people.isEmpty {
                        SchedulePeople(people: people, showsNames: model.showsPeople)
                    }
                    if let notes = extras?.notes {
                        section("Notes") { Text(notes).scaledFont(size: 11).textSelection(.enabled).tint(Color.tingAmber) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ScrollPager(pages: browser.detailPages))
            }
            .scrollIndicators(.automatic)
            // Another event starts at its top.
            .id(event.id)
        }
        .task(id: ReadKey(eventID: event.id, revision: browser.revision, hidden: browser.eventsHidden,
                          openings: model.openings)) {
            await model.readExtras(for: event)
        }
        .onDisappear { model.dropExtras() }
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: 3) {
            // H leaves only the time.
            if !event.calendarTitle.isEmpty { row("Calendar", event.calendarTitle) }
            if let reply = event.replyTitle { row("Reply", reply) }
            if !event.isBusy { row("Shows as", "Free") }
            if let location = event.location { row("Place", ScheduleText.linked(location)) }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).scaledFont(size: 11, weight: .semibold).foregroundStyle(Color.tingMuted)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func row(_ label: String, _ value: String) -> some View { row(label, AttributedString(value)) }

    private func row(_ label: String, _ value: AttributedString) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label).scaledFont(size: 11).foregroundStyle(Color.tingMuted)
                .lineLimit(1).fixedSize().frame(width: 56 * scale, alignment: .leading)
            Text(value).scaledFont(size: 11).tint(Color.tingAmber)
        }
        .accessibilityElement(children: .combine)
    }
}

/// ⇟ ⇞ from the keyboard: scrolls the scroll view it sits in by a page for each change of `pages`,
/// unless other details have the keys.
struct ScrollPager: NSViewRepresentable {
    let pages: Int
    var isActive = true

    func makeCoordinator() -> Coordinator { Coordinator(pages: pages) }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let change = pages - context.coordinator.pages
        context.coordinator.pages = pages
        guard isActive, abs(change) == 1, let scroll = view.enclosingScrollView else { return }
        if change > 0 { scroll.pageDown(nil) } else { scroll.pageUp(nil) }
    }

    final class Coordinator {
        var pages: Int
        init(pages: Int) { self.pages = pages }
    }
}
