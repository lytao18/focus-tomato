import XCTest
@testable import FocusCore

final class StatsAggregatorTests: XCTestCase {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(_ hour: Int, _ day: Int = 21, month: Int = 11, year: Int = 2026) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        return calendar.date(from: components)!
    }

    // 时长口径：排除中断，正计时计入时长但不计番茄
    func testTotalSecondsExcludesInterrupted() {
        let task = UUID()
        let records = [
            SessionRecord(taskID: task, mode: .countdown, phase: .work, actualSeconds: 1500,
                          startedAt: date(9), endedAt: date(10), isCompleted: true, isInterrupted: false),
            SessionRecord(taskID: task, mode: .stopwatch, phase: .work, actualSeconds: 600,
                          startedAt: date(10), endedAt: date(11), isCompleted: true, isInterrupted: false),
            SessionRecord(taskID: task, mode: .countdown, phase: .work, actualSeconds: 300,
                          startedAt: date(11), endedAt: date(12), isCompleted: false, isInterrupted: true),
            SessionRecord(taskID: task, mode: .countdown, phase: .shortBreak, actualSeconds: 300,
                          startedAt: date(12), endedAt: date(13), isCompleted: true, isInterrupted: false)
        ]
        let stats = StatsAggregator.stats(records: records, taskID: task, calendar: calendar, now: date(23))
        XCTAssertEqual(stats.totalSeconds, 2100)
        XCTAssertEqual(stats.sessionCount, 2)
        XCTAssertEqual(stats.pomodoroCount, 1)
        XCTAssertEqual(stats.averageSeconds, 1050)
        XCTAssertEqual(stats.activeDays, 1)
    }

    // 时段桶：9 点与 10 点都落在 9–12
    func testBucketAssignment() {
        let task = UUID()
        let records = [
            SessionRecord(taskID: task, mode: .countdown, phase: .work, actualSeconds: 900,
                          startedAt: date(9), endedAt: date(10), isCompleted: true, isInterrupted: false),
            SessionRecord(taskID: task, mode: .stopwatch, phase: .work, actualSeconds: 1200,
                          startedAt: date(10), endedAt: date(11), isCompleted: true, isInterrupted: false),
            SessionRecord(taskID: task, mode: .stopwatch, phase: .work, actualSeconds: 300,
                          startedAt: date(20), endedAt: date(21), isCompleted: true, isInterrupted: false)
        ]
        let stats = StatsAggregator.stats(records: records, taskID: task, calendar: calendar, now: date(23))
        XCTAssertEqual(stats.bucketSeconds[1], 2100)   // 9–12
        XCTAssertEqual(stats.bucketSeconds[4], 300)    // 18–22
        XCTAssertEqual(StatsAggregator.bucketIndex(for: 6), 0)
        XCTAssertEqual(StatsAggregator.bucketIndex(for: 23), 5)
    }

    // 连续天数
    func testLongestStreak() {
        let task = UUID()
        let records = [
            SessionRecord(taskID: task, mode: .countdown, phase: .work, actualSeconds: 600,
                          startedAt: date(9, 19), endedAt: date(10, 19), isCompleted: true, isInterrupted: false),
            SessionRecord(taskID: task, mode: .countdown, phase: .work, actualSeconds: 600,
                          startedAt: date(9, 20), endedAt: date(10, 20), isCompleted: true, isInterrupted: false),
            SessionRecord(taskID: task, mode: .countdown, phase: .work, actualSeconds: 600,
                          startedAt: date(9, 21), endedAt: date(10, 21), isCompleted: true, isInterrupted: false),
            SessionRecord(taskID: task, mode: .countdown, phase: .work, actualSeconds: 600,
                          startedAt: date(9, 25), endedAt: date(10, 25), isCompleted: true, isInterrupted: false)
        ]
        let stats = StatsAggregator.stats(records: records, taskID: task, calendar: calendar, now: date(23, 25))
        XCTAssertEqual(stats.activeDays, 4)
        XCTAssertEqual(stats.longestStreak, 3)
    }

    // 今日汇总只算当天
    func testTodaySeconds() {
        let task = UUID()
        let records = [
            SessionRecord(taskID: task, mode: .countdown, phase: .work, actualSeconds: 600,
                          startedAt: date(9, 20), endedAt: date(10, 20), isCompleted: true, isInterrupted: false),
            SessionRecord(taskID: task, mode: .countdown, phase: .work, actualSeconds: 900,
                          startedAt: date(9, 21), endedAt: date(10, 21), isCompleted: true, isInterrupted: false)
        ]
        XCTAssertEqual(
            StatsAggregator.todaySeconds(records: records, taskID: task, now: date(20, 21), calendar: calendar),
            900
        )
    }

    // 每日事项总结：按事项分组、排除中断与休息、未归属单列
    func testDailyByTask() {
        let a = UUID()
        let b = UUID()
        let records = [
            SessionRecord(taskID: a, mode: .countdown, phase: .work, actualSeconds: 1500,
                          startedAt: date(9), endedAt: date(10), isCompleted: true, isInterrupted: false),
            SessionRecord(taskID: a, mode: .stopwatch, phase: .work, actualSeconds: 600,
                          startedAt: date(11), endedAt: date(12), isCompleted: true, isInterrupted: false),
            SessionRecord(taskID: a, mode: .countdown, phase: .work, actualSeconds: 300,
                          startedAt: date(13), endedAt: date(14), isCompleted: false, isInterrupted: true),
            SessionRecord(taskID: b, mode: .countdown, phase: .work, actualSeconds: 1200,
                          startedAt: date(15), endedAt: date(16), isCompleted: true, isInterrupted: false),
            SessionRecord(taskID: nil, mode: .countdown, phase: .work, actualSeconds: 900,
                          startedAt: date(17), endedAt: date(18), isCompleted: true, isInterrupted: false),
            SessionRecord(taskID: b, mode: .countdown, phase: .shortBreak, actualSeconds: 300,
                          startedAt: date(18), endedAt: date(19), isCompleted: true, isInterrupted: false),
            SessionRecord(taskID: b, mode: .countdown, phase: .work, actualSeconds: 600,
                          startedAt: date(9, 20), endedAt: date(10, 20), isCompleted: true, isInterrupted: false)
        ]

        let summary = StatsAggregator.dailyByTask(records: records, day: date(12), calendar: calendar)
        XCTAssertEqual(summary.count, 3)

        let first = summary[0]
        XCTAssertEqual(first.taskID, a)
        XCTAssertEqual(first.seconds, 2100)
        XCTAssertEqual(first.sessionCount, 2)
        XCTAssertEqual(first.pomodoroCount, 1)   // 只有倒计时自然到点算番茄

        let second = summary[1]
        XCTAssertEqual(second.taskID, b)
        XCTAssertEqual(second.seconds, 1200)
        XCTAssertEqual(second.sessionCount, 1)

        let third = summary[2]
        XCTAssertNil(third.taskID)
        XCTAssertEqual(third.seconds, 900)
        XCTAssertEqual(third.sessionCount, 1)
    }
}
