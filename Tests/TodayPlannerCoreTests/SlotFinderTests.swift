import Foundation
import Testing
@testable import TodayPlannerCore

struct SlotFinderTests {
    @Test func offersTheFirstTimeInEachGapThatFits() {
        let slots = SlotFinder.suggestions(
            in: interval(9 * 60, 17 * 60), after: minute(9 * 60), duration: 20 * 60,
            busy: [interval(10 * 60 + 30, 13 * 60 + 10), interval(9 * 60 + 10, 11 * 60),
                   interval(14 * 60, 15 * 60)]
        )
        #expect(slots == [interval(790, 810), interval(900, 920)])
    }

    @Test func respectsTheCurrentTimeAndAcceptsAnExactFit() {
        let slots = SlotFinder.suggestions(
            in: interval(540, 580), after: minute(550), duration: 20 * 60,
            busy: [interval(500, 555), interval(575, 620)]
        )
        #expect(slots == [interval(555, 575)])
    }

    @Test func rejectsInvalidDurationAndAnElapsedDay() {
        let window = interval(540, 600)
        #expect(SlotFinder.suggestions(in: window, after: minute(550), duration: 0, busy: []).isEmpty)
        #expect(SlotFinder.suggestions(in: window, after: minute(600), duration: 60, busy: []).isEmpty)
    }

    @Test func aNewConflictInvalidatesAPreviousSuggestionButTouchingIntervalsAreAllowed() {
        let window = interval(540, 620)
        let requested = interval(550, 570)
        #expect(!SlotFinder.isAvailable(requested, in: window, after: minute(540), busy: [interval(569, 600)]))
        #expect(SlotFinder.isAvailable(requested, in: window, after: minute(540), busy: [interval(540, 550), interval(570, 600)]))
        #expect(!SlotFinder.isAvailable(requested, in: window, after: minute(551), busy: []))
    }

    private func minute(_ offset: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: Double(offset * 60))
    }

    private func interval(_ start: Int, _ end: Int) -> DateInterval {
        DateInterval(start: minute(start), end: minute(end))
    }
}
