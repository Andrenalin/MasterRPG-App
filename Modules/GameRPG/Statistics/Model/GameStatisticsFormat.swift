// @copyright André Trettin

import Foundation

enum GameStatisticsFormat {
    static func duration(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(0, seconds)).formatted(
            .units(
                allowed: [.hours, .minutes, .seconds],
                width: .abbreviated,
                maximumUnitCount: 2
            )
        )
    }

    static func bytes(_ byteCount: Int64) -> String {
        byteCount.formatted(.byteCount(style: .file))
    }

    /// The weekday numbers (1 = Sunday) in the calendar's week order, so the heat map starts on
    /// Monday where the week does. It always started on Sunday. See CODE_AUDIT_31 §8.5.
    static func weekdayOrder(calendar: Calendar) -> [Int] {
        let first = min(max(calendar.firstWeekday, 1), 7)
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }
}
