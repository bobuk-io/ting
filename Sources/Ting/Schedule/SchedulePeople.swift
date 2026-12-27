import AppKit
import SwiftUI
import TingCore

/// Who is invited: totals by reply, then each person after an icon of their reply.
struct SchedulePeople: View {
    typealias Person = ScheduleEventExtras.Person

    let people: [Person]
    /// Off: only the totals, until a click on them.
    let showsNames: Bool
    @State private var isOpen = false
    @State private var showsAll = false
    @Environment(\.panelTextScale) private var scale

    /// A longer list starts with these, so the notes stay near. One more is shown rather than a button for it.
    private static let firstCount = 8

    private var listed: [Person] {
        showsAll || people.count <= Self.firstCount + 1 ? people : Array(people.prefix(Self.firstCount))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if showsNames {
                header.accessibilityElement(children: .ignore).accessibilityLabel(summary).accessibilityAddTraits(.isHeader)
            } else {
                Button { isOpen.toggle() } label: { header.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .accessibilityLabel(summary)
                    .accessibilityHint(isOpen ? "Hides the names" : "Shows the names")
            }
            if showsNames || isOpen {
                ForEach(Array(listed.enumerated()), id: \.offset) { _, person in row(person) }
                if listed.count < people.count {
                    Button("Show \(people.count - listed.count) more") { showsAll = true }
                        .buttonStyle(.plain)
                        .focusable(false)
                        .scaledFont(size: 11).foregroundStyle(Color.tingLink)
                }
            }
        }
    }

    private var header: some View {
        // Side by side where both fit: the pane is narrow beside four or five days.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                title
                Spacer(minLength: 0)
                totals
            }
            VStack(alignment: .leading, spacing: 3) {
                title
                totals
            }
        }
        .foregroundStyle(Color.tingMuted)
    }

    private var title: some View {
        HStack(spacing: 4) {
            Text(people.count == 1 ? "1 person" : "\(people.count) people").scaledFont(size: 11, weight: .semibold)
            if !showsNames {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right").scaledFont(size: 8, weight: .semibold)
            }
        }
        .fixedSize()
    }

    private var counts: [(reply: Person.Reply, count: Int)] {
        Person.Reply.allCases.map { reply in (reply, people.count { $0.reply == reply }) }.filter { $0.count > 0 }
    }

    private var totals: some View {
        HStack(spacing: 7) {
            ForEach(counts, id: \.reply) { reply, count in
                HStack(spacing: 2) {
                    icon(reply, size: 10)
                    Text("\(count)").scaledFont(size: 11).monospacedDigit()
                }
            }
        }
        .fixedSize()
    }

    private var summary: String {
        ([people.count == 1 ? "1 person" : "\(people.count) people"] + counts.map { "\($0.count) \($0.reply.rawValue)" })
            .joined(separator: ", ")
    }

    private func row(_ person: Person) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            icon(person.reply, size: 12).frame(width: 14 * scale)
            Text(person.name).scaledFont(size: 12.5).lineLimit(1).truncationMode(.middle)
                .strikethrough(person.reply == .declined)
                .foregroundStyle(person.reply == .declined ? Color.tingMuted : Color.tingInk)
            if person.isOrganiser {
                Text("organiser").scaledFont(size: 10).foregroundStyle(Color.tingMuted).fixedSize()
            }
        }
        .help("\(person.name), \(person.reply.rawValue)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([person.name, person.isOrganiser ? "organiser" : nil, person.reply.rawValue]
            .compactMap { $0 }.joined(separator: ", "))
    }

    private func icon(_ reply: Person.Reply, size: CGFloat) -> some View {
        Image(systemName: reply.symbol).scaledFont(size: size, weight: .medium).foregroundStyle(reply.color)
    }
}

private extension ScheduleEventExtras.Person.Reply {
    /// Each its own shape, so the reply does not depend on colour.
    var symbol: String {
        switch self {
        case .accepted: "checkmark.circle"
        case .tentative: "minus.circle"
        case .declined: "xmark.circle"
        case .delegated: "arrow.right.circle"
        case .noAnswer: "questionmark.circle"
        }
    }

    @MainActor var color: Color {
        switch self {
        case .accepted: .tingSuccess
        case .tentative: Color(nsColor: Self.tentative)
        case .declined: .tingDanger
        case .delegated, .noAnswer: .tingMuted
        }
    }

    /// The theme's accent may be any colour; this amber stands out on light and dark panels.
    private static let tentative = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.82, green: 0.60, blue: 0.13, alpha: 1) : NSColor(srgbRed: 0.60, green: 0.40, blue: 0, alpha: 1)
    }
}
