import AppKit
import SwiftUI
import XCTest
import TingCore
@testable import Ting

/// Moving the selection in a `choose` list never changes how a row wraps, so the rows stay in place.
@MainActor
final class ChoiceRowLayoutTests: XCTestCase {
    private let width: CGFloat = 480

    func testSelectionKeepsTheRowHeight() {
        // Every length around the row's width: some wrap only when the checkmark takes room from the text.
        for length in 30...110 {
            let long = String(repeating: "n", count: length)
            assertStable(title: "short", subtitle: long)
            assertStable(title: long, subtitle: nil)
            assertStable(title: long, subtitle: long, trailing: "12 MB")
        }
    }

    func testASubtitleHasTheWholeWidth() {
        // The row's own padding is 8 points on each side.
        let font = NSFont.preferredFont(forTextStyle: .caption1)
        var text = "n"
        while ((text + "n") as NSString).size(withAttributes: [.font: font]).width < width - 18 { text += "n" }
        XCTAssertEqual(height(title: "short", subtitle: text, selected: true),
                       height(title: "short", subtitle: "n", selected: true))
    }

    private func assertStable(title: String, subtitle: String?, trailing: String? = nil, line: UInt = #line) {
        XCTAssertEqual(height(title: title, subtitle: subtitle, trailing: trailing, selected: true),
                       height(title: title, subtitle: subtitle, trailing: trailing, selected: false),
                       "\(max(title.count, subtitle?.count ?? 0)) characters", line: line)
    }

    private func height(title: String, subtitle: String?, trailing: String? = nil, selected: Bool) -> CGFloat {
        let choice = MicroAppInteraction.Choice(id: 0, title: title, subtitle: subtitle, value: "0", trailing: trailing)
        let model = MicroAppInteractionModel(.choose(prompt: "", choices: [choice]))
        model.selectedID = selected ? 0 : nil
        let list = MicroAppInteractionBody(model: model, onSubmit: {})
        return NSHostingView(rootView: list.row(choice).frame(width: width)).fittingSize.height
    }
}
