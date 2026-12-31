import Foundation
import Testing
@testable import TingCore

@Suite struct SchedulePanelSizeTests {
    private let roomy = CGSize(width: 3_000, height: 2_000)

    @Test func standardSizeBeforeAnyDrag() {
        #expect(SchedulePanelSize.size(stored: nil, available: roomy) == CGSize(width: 600, height: 680))
    }

    @Test func storedSizeIsKept() {
        let stored = CGSize(width: 900, height: 700)
        #expect(SchedulePanelSize.size(stored: stored, available: roomy) == stored)
    }

    @Test func clampsToScreenAndMinimum() {
        let small = CGSize(width: 500, height: 300)
        #expect(SchedulePanelSize.size(stored: CGSize(width: 900, height: 900), available: small)
            == CGSize(width: 500, height: 400))
        #expect(SchedulePanelSize.size(stored: CGSize(width: 100, height: 100), available: roomy)
            == CGSize(width: 600, height: 520))
    }

    @Test func minimumNeverExceedsScreen() {
        #expect(SchedulePanelSize.minimumSize(available: roomy) == CGSize(width: 600, height: 520))
        #expect(SchedulePanelSize.minimumSize(available: CGSize(width: 500, height: 450))
            == CGSize(width: 500, height: 450))
    }

    @Test func largerTextWidensOnlyANarrowerPanel() {
        #expect(SchedulePanelSize.size(stored: nil, available: roomy, textScale: 2) == CGSize(width: 1_200, height: 680))
        #expect(SchedulePanelSize.size(stored: CGSize(width: 1_400, height: 700), available: roomy, textScale: 2)
            == CGSize(width: 1_400, height: 700))
        #expect(SchedulePanelSize.size(stored: nil, available: roomy, textScale: 0.8) == CGSize(width: 600, height: 680))
        #expect(SchedulePanelSize.minimumSize(available: roomy, textScale: 1.5) == CGSize(width: 900, height: 520))
        #expect(SchedulePanelSize.size(stored: nil, available: CGSize(width: 1_000, height: 900), textScale: 2).width == 1_000)
    }

    @Test func storedSizeIsRounded() {
        #expect(SchedulePanelSize.stored(from: CGSize(width: 900.4, height: 700.6)) == CGSize(width: 900, height: 701))
    }

    @Test func draggingOnlyTheBottomEdgeAtLargeTextKeepsTheStandardWidth() {
        let stored = SchedulePanelSize.stored(after: CGSize(width: 1_200, height: 800),
                                              before: CGSize(width: 1_200, height: 680), previous: nil)
        #expect(stored == CGSize(width: 600, height: 800))
        let large = CGSize(width: 3_000, height: 2_000)
        #expect(SchedulePanelSize.size(stored: stored, available: large, textScale: 1).width == 600)
        #expect(SchedulePanelSize.size(stored: stored, available: large, textScale: 2).width == 1_200)
    }

    @Test func draggingOnlyTheWidthKeepsThePreviousHeight() {
        let previous = CGSize(width: 700, height: 750)
        #expect(SchedulePanelSize.stored(after: CGSize(width: 900.4, height: 680), before: CGSize(width: 600, height: 680),
                                         previous: previous) == CGSize(width: 900, height: 750))
        #expect(SchedulePanelSize.stored(after: CGSize(width: 900, height: 680), before: CGSize(width: 600, height: 680),
                                         previous: nil) == CGSize(width: 900, height: 680))
    }

    @Test func noChangeKeepsWhatWasStored() {
        let size = CGSize(width: 1_200, height: 680)
        #expect(SchedulePanelSize.stored(after: size, before: size, previous: nil) == nil)
        let previous = CGSize(width: 700, height: 750)
        #expect(SchedulePanelSize.stored(after: size, before: CGSize(width: 1_200.2, height: 679.8), previous: previous) == previous)
    }

    @Test func cornerDragStoresBothSidesRounded() {
        #expect(SchedulePanelSize.stored(after: CGSize(width: 900.4, height: 700.6), before: CGSize(width: 600, height: 680),
                                         previous: CGSize(width: 650, height: 650)) == CGSize(width: 900, height: 701))
    }

    @Test func thePaneKeepsItsOwnWidthUntilItIsDragged() {
        #expect(SchedulePanelSize.paneWidth(stored: nil, standard: 186, contentWidth: 536) == 186)
        #expect(SchedulePanelSize.paneWidth(stored: nil, standard: 150, contentWidth: 536) == 150)
    }

    @Test func aDraggedPaneLeavesTheViewItsRoom() {
        #expect(SchedulePanelSize.paneWidth(stored: 220, standard: 186, contentWidth: 536) == 220)
        #expect(SchedulePanelSize.paneWidth(stored: 500, standard: 186, contentWidth: 536) == 236)
        #expect(SchedulePanelSize.paneWidth(stored: 500, standard: 186, contentWidth: 936) == 500)
        #expect(SchedulePanelSize.paneWidth(stored: 20, standard: 186, contentWidth: 536) == 150)
        // Larger text needs more of the same panel.
        #expect(SchedulePanelSize.paneWidth(stored: 500, standard: 186, contentWidth: 936, textScale: 1.5) == 324)
        // Never below the view's own width, however narrow the panel.
        #expect(SchedulePanelSize.paneWidth(stored: 300, standard: 186, contentWidth: 400) == 186)
    }

    private let screen = CGRect(x: 100, y: 50, width: 1_600, height: 1_000)

    @Test func thePanelIsCenteredNearTheTopUntilItIsDragged() {
        let size = CGSize(width: 600, height: 680)
        #expect(SchedulePanelSize.frame(size: size, in: screen, offset: nil) == CGRect(x: 600, y: 210, width: 600, height: 680))
        #expect(SchedulePanelSize.frame(size: size, in: screen, offset: .zero) == SchedulePanelSize.frame(size: size, in: screen, offset: nil))
    }

    @Test func aDraggedPanelComesBackToItsPlace() {
        let dragged = CGRect(x: 150, y: 300, width: 600, height: 680)
        let offset = SchedulePanelSize.offset(of: dragged, in: screen)
        #expect(offset == CGSize(width: -450, height: 90))
        #expect(SchedulePanelSize.frame(size: dragged.size, in: screen, offset: offset) == dragged)
        // Another size keeps the top center.
        let wide = SchedulePanelSize.frame(size: CGSize(width: 700, height: 600), in: screen, offset: offset)
        #expect(wide == CGRect(x: 100, y: 380, width: 700, height: 600))
    }

    @Test func aDraggedPanelIsWholeOnAnyScreen() {
        let small = CGRect(x: -900, y: 0, width: 900, height: 700)
        for (x, y) in [(-5_000.0, -5_000.0), (5_000, 5_000), (-5_000, 5_000), (5_000, -5_000)] {
            let frame = SchedulePanelSize.frame(size: CGSize(width: 600, height: 520), in: small, offset: CGSize(width: x, height: y))
            #expect(small.contains(frame), "\(x), \(y)")
        }
        // Larger than the screen: the header and the left edge are in view.
        let large = SchedulePanelSize.frame(size: CGSize(width: 1_000, height: 800), in: small, offset: CGSize(width: 50, height: -50))
        #expect(large.minX == small.minX && large.maxY == small.maxY)
    }
}
