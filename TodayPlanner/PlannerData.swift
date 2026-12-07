import Foundation

struct PlannerReminder: Identifiable, Hashable {
    let id: String
    let title: String
    let dueDate: Date?
    let hasDueTime: Bool
}

struct PlannerEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let slot: DateInterval
    let calendarName: String
    var calendarID: String?
    var isAllDay = false
    var blocksTime = true
}

struct CalendarDestination: Identifiable {
    let id: String
    let name: String
    let account: String
}

struct DaySnapshot {
    let day: DateInterval
    let reminders: [PlannerReminder]
    var events: [PlannerEvent]
    let destinations: [CalendarDestination]
    let defaultCalendarID: String?
    var linkedEvents: [String: PlannerEvent]
}
