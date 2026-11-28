import Foundation

/// 会话记录的纯数据形态，便于统计函数单测（不依赖 SwiftData）
public struct SessionRecord: Sendable, Identifiable {
    public let id: UUID
    public let taskID: UUID?
    public let mode: TimerMode
    public let phase: SessionPhase
    public let actualSeconds: Int
    public let startedAt: Date
    public let endedAt: Date
    public let isCompleted: Bool
    public let isInterrupted: Bool

    public init(
        id: UUID = UUID(),
        taskID: UUID?,
        mode: TimerMode,
        phase: SessionPhase,
        actualSeconds: Int,
        startedAt: Date,
        endedAt: Date,
        isCompleted: Bool,
        isInterrupted: Bool
    ) {
        self.id = id
        self.taskID = taskID
        self.mode = mode
        self.phase = phase
        self.actualSeconds = actualSeconds
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.isCompleted = isCompleted
        self.isInterrupted = isInterrupted
    }
}

public struct DayTotal: Sendable, Identifiable {
    public var id: Date { day }
    public let day: Date
    public let seconds: Int

    public init(day: Date, seconds: Int) {
        self.day = day
        self.seconds = seconds
    }
}

public struct TaskStats: Sendable {
    public let totalSeconds: Int
    public let sessionCount: Int
    public let averageSeconds: Int
    public let activeDays: Int
    public let longestStreak: Int
    public let bucketSeconds: [Int]
    public let dailySeries: [DayTotal]
    public let pomodoroCount: Int

    public init(
        totalSeconds: Int,
        sessionCount: Int,
        averageSeconds: Int,
        activeDays: Int,
        longestStreak: Int,
        bucketSeconds: [Int],
        dailySeries: [DayTotal],
        pomodoroCount: Int
    ) {
        self.totalSeconds = totalSeconds
        self.sessionCount = sessionCount
        self.averageSeconds = averageSeconds
        self.activeDays = activeDays
        self.longestStreak = longestStreak
        self.bucketSeconds = bucketSeconds
        self.dailySeries = dailySeries
        self.pomodoroCount = pomodoroCount
    }
}

/// 某个自然日里、按事项聚合的结果（用于每日事项总结）
public struct TaskDaySummary: Sendable, Identifiable {
    public let taskID: UUID?
    public let seconds: Int
    public let sessionCount: Int
    public let pomodoroCount: Int

    public var id: String { taskID?.uuidString ?? "unassigned" }

    public init(taskID: UUID?, seconds: Int, sessionCount: Int, pomodoroCount: Int) {
        self.taskID = taskID
        self.seconds = seconds
        self.sessionCount = sessionCount
        self.pomodoroCount = pomodoroCount
    }
}

public enum StatsAggregator {

    /// 时段桶边界（小时）：6–9 / 9–12 / 12–14 / 14–18 / 18–22 / 22–24，凌晨归入第一桶
    public static let bucketBounds: [Int] = [6, 9, 12, 14, 18, 22, 24]

    public static func stats(
        records: [SessionRecord],
        taskID: UUID? = nil,
        calendar: Calendar = .current,
        now: Date = .now,
        dailySeriesDays: Int = 14
    ) -> TaskStats {
        let work = records.filter { $0.phase == .work && !$0.isInterrupted }
        let scoped: [SessionRecord]
        if let taskID {
            scoped = work.filter { $0.taskID == taskID }
        } else {
            scoped = work
        }

        let total = scoped.reduce(0) { $0 + max(0, $1.actualSeconds) }
        let completed = scoped.filter { $0.isCompleted }
        let count = completed.count
        let average = count > 0 ? total / count : 0
        let pomodoros = completed.filter { $0.mode == .countdown }.count

        let days = Set(scoped.map { calendar.startOfDay(for: $0.startedAt) })
        let longest = longestStreak(days: days, calendar: calendar)

        var buckets = Array(repeating: 0, count: bucketBounds.count - 1)
        for record in scoped {
            let hour = calendar.component(.hour, from: record.startedAt)
            buckets[bucketIndex(for: hour)] += max(0, record.actualSeconds)
        }

        let today = calendar.startOfDay(for: now)
        var series: [DayTotal] = []
        for offset in stride(from: dailySeriesDays - 1, through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let seconds = scoped
                .filter { calendar.isDate($0.startedAt, inSameDayAs: day) }
                .reduce(0) { $0 + max(0, $1.actualSeconds) }
            series.append(DayTotal(day: day, seconds: seconds))
        }

        return TaskStats(
            totalSeconds: total,
            sessionCount: count,
            averageSeconds: average,
            activeDays: days.count,
            longestStreak: longest,
            bucketSeconds: buckets,
            dailySeries: series,
            pomodoroCount: pomodoros
        )
    }

    public static func todaySeconds(
        records: [SessionRecord],
        taskID: UUID? = nil,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Int {
        records
            .filter { $0.phase == .work && !$0.isInterrupted }
            .filter { taskID == nil || $0.taskID == taskID }
            .filter { calendar.isDate($0.startedAt, inSameDayAs: now) }
            .reduce(0) { $0 + max(0, $1.actualSeconds) }
    }

    /// 某一天按事项聚合的总结（只算 work 且未中断的会话，口径与 F13 一致）
    public static func dailyByTask(
        records: [SessionRecord],
        day: Date,
        calendar: Calendar = .current
    ) -> [TaskDaySummary] {
        let scoped = records.filter {
            $0.phase == .work && !$0.isInterrupted
                && calendar.isDate($0.startedAt, inSameDayAs: day)
        }

        var seconds: [UUID: Int] = [:]
        var counts: [UUID: Int] = [:]
        var pomodoros: [UUID: Int] = [:]
        var unassignedSeconds = 0
        var unassignedCount = 0
        var unassignedPomodoros = 0

        for record in scoped {
            let amount = max(0, record.actualSeconds)
            if let taskID = record.taskID {
                seconds[taskID, default: 0] += amount
                if record.isCompleted {
                    counts[taskID, default: 0] += 1
                    if record.mode == .countdown {
                        pomodoros[taskID, default: 0] += 1
                    }
                }
            } else {
                unassignedSeconds += amount
                if record.isCompleted {
                    unassignedCount += 1
                    if record.mode == .countdown {
                        unassignedPomodoros += 1
                    }
                }
            }
        }

        var result = seconds.map { taskID, value in
            TaskDaySummary(
                taskID: taskID,
                seconds: value,
                sessionCount: counts[taskID] ?? 0,
                pomodoroCount: pomodoros[taskID] ?? 0
            )
        }
        result.sort { $0.seconds > $1.seconds }

        if unassignedSeconds > 0 || unassignedCount > 0 {
            result.append(
                TaskDaySummary(
                    taskID: nil,
                    seconds: unassignedSeconds,
                    sessionCount: unassignedCount,
                    pomodoroCount: unassignedPomodoros
                )
            )
        }
        return result
    }

    public static func bucketIndex(for hour: Int) -> Int {
        guard bucketBounds.count >= 2 else { return 0 }
        for index in 0..<(bucketBounds.count - 1) {
            if hour >= bucketBounds[index] && hour < bucketBounds[index + 1] {
                return index
            }
        }
        return hour < bucketBounds.first! ? 0 : bucketBounds.count - 2
    }

    private static func longestStreak(days: Set<Date>, calendar: Calendar) -> Int {
        guard !days.isEmpty else { return 0 }
        var longest = 1
        var current = 1
        var previous: Date?
        for day in days.sorted() {
            if let previous,
               let diff = calendar.dateComponents([.day], from: previous, to: day).day,
               diff == 1 {
                current += 1
            } else {
                current = 1
            }
            longest = max(longest, current)
            previous = day
        }
        return longest
    }
}
