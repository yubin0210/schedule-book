import Foundation
import Observation

@MainActor
@Observable
final class TodayPlannerModel {
    private let store = EventKitPlannerStore()
    @ObservationIgnored private var refreshVersion = 0
    private var sampleStart: Date?

    private(set) var snapshot: DaySnapshot?
    private(set) var isConnecting = false
    private(set) var status: String?
    private(set) var error: String?
    var selectedReminder: PlannerReminder?
    var isSample: Bool { sampleStart != nil }
    var needsSettings: Bool { store.needsSettings }

    func connect() async {
        isConnecting = true
        sampleStart = nil
        snapshot = nil
        status = nil
        error = nil
        defer { isConnecting = false }

        do {
            try await store.requestAccess()
            await refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func refresh() async {
        guard !isSample else { return }
        refreshVersion += 1
        let activeVersion = refreshVersion
        guard store.hasAccess else {
            snapshot = nil
            selectedReminder = nil
            return
        }
        do {
            let fetched = try await store.snapshot()
            guard refreshVersion == activeVersion, !isSample else { return }
            snapshot = fetched
            error = nil
        } catch {
            guard refreshVersion == activeVersion, !isSample else { return }
            self.error = error.localizedDescription
        }
    }

    func showSample() {
        let calendar = Calendar.current
        let day = calendar.dateInterval(of: .day, for: .now)!
        func time(_ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day.start)!
        }
        sampleStart = time(9)
        error = nil
        status = nil
        let appointments = [
            PlannerEvent(id: "sample-meeting", title: "팀 회의",
                         slot: DateInterval(start: time(10), end: time(11)), calendarName: "샘플 일정"),
            PlannerEvent(id: "sample-lunch", title: "점심 약속",
                         slot: DateInterval(start: time(12), end: time(13, 10)), calendarName: "샘플 일정"),
            PlannerEvent(id: "sample-appointment", title: "병원 방문",
                         slot: DateInterval(start: time(14), end: time(15)), calendarName: "샘플 일정"),
        ]
        let reminders = [
            PlannerReminder(id: "sample-proposal", title: "견적서 보내기",
                            dueDate: calendar.date(byAdding: .day, value: 2, to: day.start), hasDueTime: false),
            PlannerReminder(id: "sample-document", title: "발표 자료 초안 쓰기",
                            dueDate: nil, hasDueTime: false),
            PlannerReminder(id: "sample-photos", title: "여행 사진 정리하기",
                            dueDate: nil, hasDueTime: false),
        ]
        snapshot = DaySnapshot(day: day, reminders: reminders, events: appointments,
                               destinations: [], defaultCalendarID: nil, linkedEvents: [:])
    }

    func suggestions(for reminder: PlannerReminder, minutes: Int) -> [DateInterval] {
        guard let snapshot else { return [] }
        let reference = sampleStart ?? Date(timeIntervalSince1970: ceil(Date.now.timeIntervalSince1970 / 60) * 60)
        let currentEventID = snapshot.linkedEvents[reminder.id]?.id
        let busy = snapshot.events.filter { $0.blocksTime && $0.id != currentEventID }.map(\.slot)
        return SlotFinder.suggestions(in: snapshot.day, after: reference, duration: Double(minutes * 60), busy: busy)
    }

    func preferredDestination(for reminder: PlannerReminder) -> String? {
        guard let snapshot else { return nil }
        let preferred = snapshot.linkedEvents[reminder.id]?.calendarID ?? snapshot.defaultCalendarID
        return snapshot.destinations.first(where: { $0.id == preferred })?.id
            ?? snapshot.destinations.first?.id
    }

    func save(_ reminder: PlannerReminder, slot: DateInterval, destination: String?) throws {
        guard var day = snapshot else { throw PlannerError.eventUnavailable }
        let saved: PlannerEvent
        if isSample {
            saved = PlannerEvent(id: "planned-\(reminder.id)", title: reminder.title, slot: slot,
                                 calendarName: "샘플 일정")
            status = "샘플 일정에 배치했어요."
        } else {
            guard let destination else { throw PlannerError.destinationUnavailable }
            saved = try store.save(reminder, in: slot, to: destination)
            status = "\(saved.calendarName)에 저장했어요."
        }

        refreshVersion += 1
        let previousID = day.linkedEvents[reminder.id]?.id
        day.events.removeAll { $0.id == saved.id || $0.id == previousID }
        day.events.append(saved)
        day.events.sort { $0.slot.start < $1.slot.start }
        day.linkedEvents[reminder.id] = saved
        snapshot = day
    }
}
