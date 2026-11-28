import Foundation

/// 一门课在某一周的某一天生成的一次具体上课时间
public struct CourseOccurrence: Sendable, Identifiable, Hashable {
    public let id: String
    public let courseID: UUID
    public let title: String
    public let location: String
    public let teacher: String
    public let start: Date
    public let end: Date
    public let week: Int

    public init(
        id: String,
        courseID: UUID,
        title: String,
        location: String,
        teacher: String,
        start: Date,
        end: Date,
        week: Int
    ) {
        self.id = id
        self.courseID = courseID
        self.title = title
        self.location = location
        self.teacher = teacher
        self.start = start
        self.end = end
        self.week = week
    }
}

/// 把「学期 + 课程表」展开成具体的日历事件（逐周生成单次事件，不写 RRULE）
public enum CourseExpander {

    public static func occurrences(
        courses: [Course],
        semester: Semester,
        calendar: Calendar = .current
    ) -> [CourseOccurrence] {
        let firstMonday = calendar.startOfDay(for: semester.firstWeekMonday)
        let totalWeeks = max(1, semester.totalWeeks)

        var result: [CourseOccurrence] = []

        for course in courses where !course.isDeleted && !course.name.isEmpty {
            let weekStart = max(1, course.weekStart)
            let weekEnd = min(totalWeeks, max(weekStart, course.weekEnd))
            guard weekStart <= weekEnd else { continue }

            for week in weekStart...weekEnd {
                guard course.weekPattern.includes(week: week) else { continue }
                guard let day = calendar.date(
                    byAdding: .day,
                    value: (week - 1) * 7 + (course.weekday - 1),
                    to: firstMonday
                ) else { continue }

                guard let start = date(on: day, minutes: course.startMinutes, calendar: calendar) else { continue }
                guard let end = date(on: day, minutes: course.endMinutes, calendar: calendar) else { continue }

                let dayKey = dayKey(for: start, calendar: calendar)
                result.append(
                    CourseOccurrence(
                        id: "\(course.id.uuidString)-\(dayKey)",
                        courseID: course.id,
                        title: course.name,
                        location: course.location,
                        teacher: course.teacher,
                        start: start,
                        end: end,
                        week: week
                    )
                )
            }
        }

        return result.sorted { $0.start < $1.start }
    }

    /// 某周某天的某节时间
    public static func date(
        semester: Semester,
        week: Int,
        weekday: Int,
        minutes: Int,
        calendar: Calendar = .current
    ) -> Date? {
        let firstMonday = calendar.startOfDay(for: semester.firstWeekMonday)
        guard let day = calendar.date(
            byAdding: .day,
            value: (max(1, week) - 1) * 7 + (max(1, min(7, weekday)) - 1),
            to: firstMonday
        ) else { return nil }
        return date(on: day, minutes: minutes, calendar: calendar)
    }

    private static func date(on day: Date, minutes: Int, calendar: Calendar) -> Date? {
        let clamped = min(max(0, minutes), 24 * 60 - 1)
        return calendar.date(
            bySettingHour: clamped / 60,
            minute: clamped % 60,
            second: 0,
            of: day
        )
    }

    private static func dayKey(for date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d%02d%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }
}
