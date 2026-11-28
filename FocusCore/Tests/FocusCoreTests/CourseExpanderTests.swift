import XCTest
@testable import FocusCore

final class CourseExpanderTests: XCTestCase {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func semester(totalWeeks: Int = 4) -> Semester {
        Semester(name: "2026 秋", firstWeekMonday: day(2026, 11, 16), totalWeeks: totalWeeks)
    }

    private func course(
        weekday: Int,
        weekStart: Int = 1,
        weekEnd: Int = 4,
        pattern: WeekPattern = .all
    ) -> Course {
        Course(
            semesterID: nil,
            name: "高等数学",
            weekday: weekday,
            periodStart: 1,
            periodEnd: 2,
            startMinutes: 8 * 60,
            endMinutes: 9 * 60 + 40,
            weekStart: weekStart,
            weekEnd: weekEnd,
            weekPattern: pattern
        )
    }

    // 每周课：4 周生成 4 次，日期落在每周同一天
    func testWeeklyOccurrences() {
        let occurrences = CourseExpander.occurrences(
            courses: [course(weekday: 2)],
            semester: semester(),
            calendar: calendar
        )

        XCTAssertEqual(occurrences.count, 4)

        let components = calendar.dateComponents([.month, .day, .hour, .minute], from: occurrences[0].start)
        XCTAssertEqual(components.month, 11)
        XCTAssertEqual(components.day, 17)   // 第 1 周周二
        XCTAssertEqual(components.hour, 8)
        XCTAssertEqual(components.minute, 0)

        let second = calendar.dateComponents([.day], from: occurrences[1].start)
        XCTAssertEqual(second.day, 24)

        let end = calendar.dateComponents([.hour, .minute], from: occurrences[0].end)
        XCTAssertEqual(end.hour, 9)
        XCTAssertEqual(end.minute, 40)
    }

    // 单周课：只出现在第 1、3 周
    func testOddWeekOccurrences() {
        let occurrences = CourseExpander.occurrences(
            courses: [course(weekday: 3, pattern: .odd)],
            semester: semester(),
            calendar: calendar
        )

        XCTAssertEqual(occurrences.count, 2)
        XCTAssertEqual(occurrences.map(\.week), [1, 3])
        let first = calendar.dateComponents([.month, .day], from: occurrences[0].start)
        XCTAssertEqual(first.month, 11)
        XCTAssertEqual(first.day, 18)   // 第 1 周周三
    }

    // 周次超出学期范围时被裁掉
    func testWeekRangeClamped() {
        let occurrences = CourseExpander.occurrences(
            courses: [course(weekday: 1, weekStart: 5, weekEnd: 20)],
            semester: semester(totalWeeks: 4),
            calendar: calendar
        )
        XCTAssertTrue(occurrences.isEmpty)
    }

    // 星期与时间换算
    func testSingleDate() {
        let date = CourseExpander.date(
            semester: semester(totalWeeks: 16),
            week: 2,
            weekday: 7,
            minutes: 14 * 60 + 30,
            calendar: calendar
        )
        let components = calendar.dateComponents([.month, .day, .hour, .minute], from: date!)
        XCTAssertEqual(components.month, 11)
        XCTAssertEqual(components.day, 29)   // 第 2 周周日
        XCTAssertEqual(components.hour, 14)
        XCTAssertEqual(components.minute, 30)
    }
}
