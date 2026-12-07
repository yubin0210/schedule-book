import EventKit
import Foundation

@MainActor
final class EventKitPlannerStore {
    private let eventStore: EKEventStore
    private let linksURL: URL
    private let now: () -> Date
    private var links: [String: CalendarLink] = [:]
    private var canReadLinks = true

    private struct CalendarLink: Codable {
        var token = UUID()
        var eventID: String?
        var externalID: String?
        var savedStart: Date?
        var pendingStart: Date?

        var marker: URL {
            // The marker also lets a retry find an event if its save succeeded before the local write.
            URL(string: "todayplanner://time-block/\(token.uuidString)")!
        }
    }

    init(
        eventStore: EKEventStore = EKEventStore(),
        linksURL: URL = URL.applicationSupportDirectory.appending(path: "TodayPlanner/calendar-links.json"),
        now: @escaping () -> Date = { .now }
    ) {
        self.eventStore = eventStore
        self.linksURL = linksURL
        self.now = now

        do {
            let data = try Data(contentsOf: linksURL)
            self.links = try JSONDecoder().decode([String: CalendarLink].self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // First launch has no saved associations.
        } catch {
            self.canReadLinks = false
        }
    }

    var hasAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
            && EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    }

    var needsSettings: Bool {
        [.event, .reminder].contains { (entity: EKEntityType) in
            let status = EKEventStore.authorizationStatus(for: entity)
            return status == .denied || status == .restricted
        }
    }

    func requestAccess() async throws {
        if EKEventStore.authorizationStatus(for: .event) != .fullAccess {
            _ = try await eventStore.requestFullAccessToEvents()
        }
        if EKEventStore.authorizationStatus(for: .reminder) == .notDetermined {
            _ = try await eventStore.requestFullAccessToReminders()
        }
        guard hasAccess else { throw PlannerError.permission }
    }

    func snapshot() async throws -> DaySnapshot {
        guard hasAccess else { throw PlannerError.permission }
        let day = dayContaining(now())
        let predicate = eventStore.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let reminders: [PlannerReminder] = try await withCheckedThrowingContinuation { continuation in
            eventStore.fetchReminders(matching: predicate) { items in
                guard let items else {
                    continuation.resume(throwing: PlannerError.remindersUnavailable)
                    return
                }
                continuation.resume(returning: items.map(Self.reminderData))
            }
        }
        let sortedReminders = reminders.sorted {
            let first = $0.dueDate ?? .distantFuture
            let second = $1.dueDate ?? .distantFuture
            if first == second { return $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            return first < second
        }
        let destinations = eventStore.calendars(for: .event)
            .filter(\.allowsContentModifications)
            .map { CalendarDestination(id: $0.calendarIdentifier, name: $0.title, account: $0.source.title) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let linked = sortedReminders.compactMap { reminder in
            linkedEvent(for: reminder.id).map { (reminder.id, $0) }
        }
        return DaySnapshot(
            day: day, reminders: sortedReminders, events: events(in: day).compactMap(Self.eventData)
                .sorted { $0.slot.start < $1.slot.start },
            destinations: destinations, defaultCalendarID: eventStore.defaultCalendarForNewEvents?.calendarIdentifier,
            linkedEvents: Dictionary(linked, uniquingKeysWith: { first, _ in first })
        )
    }

    func linkedEvent(for reminderID: String) -> PlannerEvent? {
        guard hasAccess, let link = links[reminderID] else { return nil }
        return findEvent(for: link).flatMap(Self.eventData)
    }

    func save(_ reminder: PlannerReminder, in slot: DateInterval, to calendarID: String) throws -> PlannerEvent {
        guard hasAccess else { throw PlannerError.permission }
        guard canReadLinks else { throw PlannerError.linksUnavailable }
        guard let sourceReminder = eventStore.calendarItem(withIdentifier: reminder.id) as? EKReminder,
              !sourceReminder.isCompleted else { throw PlannerError.reminderUnavailable }
        guard let destination = eventStore.calendar(withIdentifier: calendarID),
              destination.allowedEntityTypes.contains(.event),
              destination.allowsContentModifications else { throw PlannerError.destinationUnavailable }

        var link = links[reminder.id] ?? CalendarLink()
        let existing = findEvent(for: link)
        if let existing, let previous = Self.eventData(existing),
           previous.slot == slot, existing.calendar.calendarIdentifier == calendarID {
            return previous
        }

        let currentTime = now()
        let day = dayContaining(currentTime)
        let busy = events(in: day)
            .filter { $0.eventIdentifier != existing?.eventIdentifier }
            .compactMap(Self.eventData)
            .filter(\.blocksTime).map(\.slot)
        guard SlotFinder.isAvailable(slot, in: day, after: currentTime, busy: busy) else {
            throw PlannerError.slotUnavailable
        }

        // Write the identifier and search window before creating the event so a retry can recover it.
        link.pendingStart = slot.start
        try persist(link, for: reminder.id)

        let event = existing ?? EKEvent(eventStore: eventStore)
        if existing == nil {
            event.title = sourceReminder.title
            event.url = link.marker
        }
        event.calendar = destination
        event.startDate = slot.start
        event.endDate = slot.end
        event.isAllDay = false
        try eventStore.save(event, span: .thisEvent, commit: true)

        link.eventID = event.eventIdentifier
        link.externalID = event.calendarItemExternalIdentifier
        link.savedStart = event.startDate
        link.pendingStart = nil
        do {
            try persist(link, for: reminder.id)
        } catch {
            // The persisted pending link can still find the already-saved event by its marker.
            links[reminder.id] = link
        }
        guard let result = Self.eventData(event) else { throw PlannerError.eventUnavailable }
        return result
    }

    private func findEvent(for link: CalendarLink) -> EKEvent? {
        if let id = link.eventID, let event = eventStore.event(withIdentifier: id),
           event.url == link.marker || event.calendarItemExternalIdentifier == link.externalID {
            return event
        }
        if let id = link.externalID,
           let event = eventStore.calendarItems(withExternalIdentifier: id).compactMap({ $0 as? EKEvent })
            .first(where: { $0.url == link.marker }) {
            return event
        }
        for start in [link.pendingStart, link.savedStart].compactMap({ $0 }) {
            if let event = events(in: dayContaining(start)).first(where: { $0.url == link.marker }) {
                return event
            }
        }
        return nil
    }

    private func persist(_ link: CalendarLink, for reminderID: String) throws {
        var next = links
        next[reminderID] = link
        try FileManager.default.createDirectory(at: linksURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: linksURL, options: .atomic)
        links = next
    }

    private func events(in day: DateInterval) -> [EKEvent] {
        let predicate = eventStore.predicateForEvents(withStart: day.start, end: day.end, calendars: nil)
        return eventStore.events(matching: predicate)
    }

    private func dayContaining(_ date: Date) -> DateInterval {
        // Calendar.current always provides a day interval for the current instant, including DST changes.
        Calendar.current.dateInterval(of: .day, for: date)!
    }

    private nonisolated static func reminderData(_ reminder: EKReminder) -> PlannerReminder {
        let due = reminder.dueDateComponents
        let dueDate = due.flatMap { ($0.calendar ?? .current).date(from: $0) }
        return PlannerReminder(id: reminder.calendarItemIdentifier, title: reminder.title ?? "제목 없는 할 일",
                               dueDate: dueDate, hasDueTime: due?.hour != nil)
    }

    private nonisolated static func eventData(_ event: EKEvent) -> PlannerEvent? {
        guard let id = event.eventIdentifier, let start = event.startDate,
              let end = event.endDate, start <= end else { return nil }
        let blocksTime = event.isAllDay
            ? event.availability == .busy || event.availability == .unavailable
            : event.availability != .free
        return PlannerEvent(id: id, title: event.title ?? "제목 없는 일정",
                            slot: DateInterval(start: start, end: end), calendarName: event.calendar.title,
                            calendarID: event.calendar.calendarIdentifier, isAllDay: event.isAllDay, blocksTime: blocksTime)
    }
}

enum PlannerError: LocalizedError {
    case permission, remindersUnavailable, reminderUnavailable, destinationUnavailable
    case slotUnavailable, linksUnavailable, eventUnavailable

    var errorDescription: String? {
        switch self {
        case .permission: "설정에서 캘린더와 미리 알림 접근을 허용해 주세요."
        case .remindersUnavailable: "미리 알림을 불러오지 못했습니다. 다시 시도해 주세요."
        case .reminderUnavailable: "이미 완료됐거나 미리 알림에서 삭제된 할 일입니다."
        case .destinationUnavailable: "이 캘린더에는 일정을 저장할 수 없습니다. 다른 캘린더를 선택해 주세요."
        case .slotUnavailable: "이미 지난 시간이거나 다른 일정과 겹칩니다. 새 시간을 선택해 주세요."
        case .linksUnavailable: "기기에 저장된 일정 연결을 읽을 수 없습니다."
        case .eventUnavailable: "저장 결과를 확인할 수 없습니다. 일정을 새로고침해 주세요."
        }
    }
}
