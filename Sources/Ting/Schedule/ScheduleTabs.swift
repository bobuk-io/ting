import BobukUI
import SwiftUI
import TingCore

/// Schedule · Day · Week · Month · Year in the header; the letters switch views from the keyboard.
struct ScheduleTabs: View {
    let mode: ScheduleViewMode
    /// The letters alone, for a header without room for the names.
    var compact = false
    let onSelect: (ScheduleViewMode) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ScheduleViewMode.allCases, id: \.self) { item in
                let active = item == mode
                Button { onSelect(item) } label: {
                    HStack(spacing: 4) {
                        Text(item.keyLabel).scaledFont(size: 9, weight: .semibold, design: .monospaced)
                        if !compact { Text(item.title).scaledFont(size: 11, weight: active ? .semibold : .regular) }
                    }
                    .foregroundStyle(active ? Color.tingAmber : Color.tingMuted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(active ? Color.tingAmber.opacity(0.18) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .focusable(false)
                .help("\(item.title) · \(item.keyLabel)")
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Schedule view")
    }
}
