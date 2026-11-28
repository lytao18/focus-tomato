import Foundation
import SwiftData

/// 单双周规则
public enum WeekPattern: String, Codable, CaseIterable, Sendable, Identifiable {
    case all
    case odd
    case even

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .all: return "每周"
        case .odd: return "单周"
        case .even: return "双周"
        }
    }

    public func includes(week: Int) -> Bool {
        switch self {
        case .all: return true
        case .odd: return week % 2 == 1
        case .even: return week % 2 == 0
        }
    }
}

/// 使用身份：学生课表 or 教师课表
public enum TimetableRole: String, Codable, CaseIterable, Sendable, Identifiable {
    case student
    case teacher

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .student: return "学生"
        case .teacher: return "教师"
        }
    }
}

/// 节次时间的来源
public enum PeriodSource: String, Codable, Sendable {
    case ocr
    case manual
    case template
    case `default`
}

/// 学期。`firstWeekMonday` 统一存周一 00:00 的日期，用来计算每周具体日期。
@Model
public final class Semester {
    public var id: UUID = UUID()
    public var name: String = ""
    public var firstWeekMonday: Date = Date()
    public var totalWeeks: Int = 16
    public var isActive: Bool = true
    /// 学生 / 教师身份，决定课表里显示「教师」还是「班级」
    public var roleRaw: String = TimetableRole.student.rawValue
    public var createdAt: Date = Date()

    public init(
        name: String = "",
        firstWeekMonday: Date = Date(),
        totalWeeks: Int = 16,
        isActive: Bool = true,
        role: TimetableRole = .student
    ) {
        self.name = name
        self.firstWeekMonday = firstWeekMonday
        self.totalWeeks = totalWeeks
        self.isActive = isActive
        self.roleRaw = role.rawValue
    }

    public var role: TimetableRole {
        get { TimetableRole(rawValue: roleRaw) ?? .student }
        set { roleRaw = newValue.rawValue }
    }
}

/// 节次作息时间。第 1 节 08:00-08:45 这类信息一条一个。
@Model
public final class PeriodSlot {
    public var id: UUID = UUID()
    public var semesterID: UUID?
    public var index: Int = 1
    public var startMinutes: Int = 0
    public var endMinutes: Int = 0
    public var label: String = ""
    public var sourceRaw: String = PeriodSource.default.rawValue
    public var createdAt: Date = Date()

    public init(
        semesterID: UUID?,
        index: Int,
        startMinutes: Int,
        endMinutes: Int,
        label: String = "",
        source: PeriodSource = .default
    ) {
        self.semesterID = semesterID
        self.index = index
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
        self.label = label
        self.sourceRaw = source.rawValue
    }

    public var source: PeriodSource {
        get { PeriodSource(rawValue: sourceRaw) ?? .default }
        set { sourceRaw = newValue.rawValue }
    }
}

/// 一门课。按「周次 + 星期 + 起止时间」描述，具体日期由 `CourseExpander` 逐周展开。
@Model
public final class Course {
    public var id: UUID = UUID()
    public var semesterID: UUID?
    public var name: String = ""
    public var teacher: String = ""
    /// 教师身份时显示的授课班级/专业
    public var classGroup: String = ""
    public var location: String = ""
    /// 1 = 周一 … 7 = 周日
    public var weekday: Int = 1
    public var periodStart: Int = 1
    public var periodEnd: Int = 1
    /// 当日起始分钟数（08:00 记为 480）
    public var startMinutes: Int = 480
    public var endMinutes: Int = 535
    public var weekStart: Int = 1
    public var weekEnd: Int = 16
    public var weekPatternRaw: String = WeekPattern.all.rawValue
    public var colorHex: String = ""
    public var notes: String = ""
    public var isDeleted: Bool = false
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()

    public init(
        semesterID: UUID?,
        name: String,
        teacher: String = "",
        location: String = "",
        weekday: Int = 1,
        periodStart: Int = 1,
        periodEnd: Int = 1,
        startMinutes: Int = 480,
        endMinutes: Int = 535,
        weekStart: Int = 1,
        weekEnd: Int = 16,
        weekPattern: WeekPattern = .all
    ) {
        self.semesterID = semesterID
        self.name = name
        self.teacher = teacher
        self.location = location
        self.weekday = weekday
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
        self.weekStart = weekStart
        self.weekEnd = weekEnd
        self.weekPatternRaw = weekPattern.rawValue
        self.colorHex = colorHex
    }

    /// 「第 3–9 周 · 单周」这样的展示文案
    public var weekText: String {
        let range = "第 \(weekStart)–\(weekEnd) 周"
        return weekPattern == .all ? range : "\(range) · \(weekPattern.displayName)"
    }

    /// 这一周是否上这门课（含起止周与单双周）
    public func isActive(in week: Int) -> Bool {
        let start = max(1, weekStart)
        let end = max(start, weekEnd)
        guard week >= start, week <= end else { return false }
        return weekPattern.includes(week: week)
    }

    public var weekPattern: WeekPattern {
        get { WeekPattern(rawValue: weekPatternRaw) ?? .all }
        set { weekPatternRaw = newValue.rawValue }
    }

    public var weekdayText: String {
        let names = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        let index = min(max(weekday - 1, 0), 6)
        return names[index]
    }

    public var timeText: String {
        "\(Self.minutesText(startMinutes))-\(Self.minutesText(endMinutes))"
    }

    public static func minutesText(_ minutes: Int) -> String {
        let normalized = max(0, minutes)
        return String(format: "%02d:%02d", normalized / 60, normalized % 60)
    }
}
