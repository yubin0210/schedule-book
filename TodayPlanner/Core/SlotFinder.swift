import Foundation

enum SlotFinder {
    static func suggestions(
        in window: DateInterval, after earliest: Date, duration: TimeInterval,
        busy: [DateInterval], limit: Int = 3
    ) -> [DateInterval] {
        guard duration.isFinite, duration > 0, limit > 0 else { return [] }
        var cursor = max(window.start, earliest)
        guard cursor < window.end else { return [] }

        let occupied = busy.filter { $0.duration > 0 && $0.end > cursor && $0.start < window.end }
            .sorted { $0.start < $1.start }
        var results: [DateInterval] = []

        for interval in occupied {
            if interval.start.timeIntervalSince(cursor) >= duration {
                results.append(DateInterval(start: cursor, duration: duration))
                if results.count == limit { return results }
            }
            cursor = max(cursor, interval.end)
        }

        if window.end.timeIntervalSince(cursor) >= duration {
            results.append(DateInterval(start: cursor, duration: duration))
        }
        return results
    }

    static func isAvailable(
        _ requested: DateInterval, in window: DateInterval, after earliest: Date, busy: [DateInterval]
    ) -> Bool {
        requested.duration > 0 && requested.start >= max(window.start, earliest) && requested.end <= window.end
            && !busy.contains { $0.duration > 0 && $0.start < requested.end && $0.end > requested.start }
    }
}
