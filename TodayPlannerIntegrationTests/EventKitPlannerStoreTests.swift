import EventKit
import XCTest
@testable import TodayPlanner

final class EventKitPlannerStoreTests: XCTestCase {
    @MainActor
    func testPlanningMovesOneCalendarEventAndPreservesTheReminder() async throws {
        let eventStore = EKEventStore()
        let eventsAllowed = try await eventStore.requestFullAccessToEvents()
        let remindersAllowed = try await eventStore.requestFullAccessToReminders()
        XCTAssertTrue(eventsAllowed)
        XCTAssertTrue(remindersAllowed)

        let source = try XCTUnwrap(eventStore.sources.first { $0.sourceType == .local })
        let events = try makeCalendar(for: .event, source: source, in: eventStore)
        defer { try? eventStore.removeCalendar(events, commit: true) }
        let reminders = try makeCalendar(for: .reminder, source: source, in: eventStore)
        defer { try? eventStore.removeCalendar(reminders, commit: true) }

        let calendar = Calendar.current
        let testDay = try XCTUnwrap(calendar.date(byAdding: .day, value: 14, to: .now))
        let day = try XCTUnwrap(calendar.dateInterval(of: .day, for: testDay))
        let start = day.start.addingTimeInterval(9 * 3600)
        let original = EKReminder(eventStore: eventStore)
        original.title = "견적서 보내기"
        original.calendar = reminders
        let due = calendar.dateComponents([.year, .month, .day], from: day.end)
        original.dueDateComponents = due
        try eventStore.save(original, commit: true)

        let files = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: files) }
        let links = files.appending(path: "links.json")
        let adapter = EventKitPlannerStore(eventStore: eventStore, linksURL: links, now: { start })
        let snapshot = try await adapter.snapshot()
        let reminder = try XCTUnwrap(snapshot.reminders.first { $0.id == original.calendarItemIdentifier })

        let firstSlot = DateInterval(start: start.addingTimeInterval(600), duration: 1200)
        let first = try adapter.save(reminder, in: firstSlot, to: events.calendarIdentifier)
        XCTAssertEqual(first.slot, firstSlot)
        XCTAssertEqual(first.calendarName, events.title)

        let reopened = EventKitPlannerStore(eventStore: eventStore, linksURL: links, now: { start })
        let retried = try reopened.save(reminder, in: firstSlot, to: events.calendarIdentifier)
        XCTAssertEqual(retried.id, first.id)

        let secondSlot = DateInterval(start: start.addingTimeInterval(3600), duration: 1200)
        let moved = try reopened.save(reminder, in: secondSlot, to: events.calendarIdentifier)
        let range = eventStore.predicateForEvents(withStart: day.start, end: day.end, calendars: [events])
        XCTAssertEqual(eventStore.events(matching: range).map(\.startDate), [secondSlot.start])
        let persistedReminder = try XCTUnwrap(eventStore.calendarItem(withIdentifier: reminder.id) as? EKReminder)
        XCTAssertEqual(persistedReminder.dueDateComponents?.day, due.day)
        XCTAssertNil(persistedReminder.dueDateComponents?.hour)
        XCTAssertFalse(persistedReminder.isCompleted)

        let externalEvent = try XCTUnwrap(eventStore.event(withIdentifier: moved.id))
        let editedSlot = DateInterval(start: start.addingTimeInterval(7200), duration: 1200)
        externalEvent.startDate = editedSlot.start
        externalEvent.endDate = editedSlot.end
        try eventStore.save(externalEvent, span: .thisEvent, commit: true)
        XCTAssertEqual(reopened.linkedEvent(for: reminder.id)?.slot, editedSlot)
        try eventStore.remove(externalEvent, span: .thisEvent, commit: true)
        XCTAssertNil(reopened.linkedEvent(for: reminder.id))
    }

    private func makeCalendar(for entity: EKEntityType, source: EKSource, in store: EKEventStore) throws -> EKCalendar {
        let calendar = EKCalendar(for: entity, eventStore: store)
        calendar.title = "TodayPlanner Test \(UUID().uuidString)"
        calendar.source = source
        try store.saveCalendar(calendar, commit: true)
        return calendar
    }
}
