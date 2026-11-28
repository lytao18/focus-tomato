import Foundation
import SwiftData

/// 事项优先级
public enum TaskPriority: Int, CaseIterable, Codable, Sendable, Identifiable {
    case none = 0
    case low = 1
    case medium = 2
    case high = 3

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "无"
        case .low: return "低"
        case .medium: return "中"
        case .high: return "高"
        }
    }

    public var symbolName: String {
        switch self {
        case .none: return "minus"
        case .low: return "arrow.down"
        case .medium: return "equal"
        case .high: return "arrow.up"
        }
    }
}

/// 事项（待办）。字段按 CloudKit 约束设计：全部有默认值、无唯一约束、关系可空。
@Model
public final class TaskItem {
    public var id: UUID = UUID()
    public var title: String = ""
    public var notes: String = ""
    public var createdAt: Date = Date()
    public var deadline: Date?
    public var estimatedPomodoros: Int = 0
    public var completedPomodoros: Int = 0
    public var isCompleted: Bool = false
    public var sortOrder: Int = 0
    public var isDeleted: Bool = false
    /// 优先级原始值，见 `TaskPriority`
    public var priorityRaw: Int = 0
    /// 该事项的自定专注目标（秒），0 表示未设置
    public var targetSeconds: Int = 0
    public var completedAt: Date?

    public init(
        title: String = "",
        notes: String = "",
        deadline: Date? = nil,
        estimatedPomodoros: Int = 0,
        sortOrder: Int = 0,
        priority: TaskPriority = .none
    ) {
        self.title = title
        self.notes = notes
        self.deadline = deadline
        self.estimatedPomodoros = estimatedPomodoros
        self.sortOrder = sortOrder
        self.priorityRaw = priority.rawValue
    }

    public var priority: TaskPriority {
        get { TaskPriority(rawValue: priorityRaw) ?? .none }
        set { priorityRaw = newValue.rawValue }
    }

    /// 距截止的剩余时间（负数表示已逾期）
    public func deadlineRemaining(now: Date = .now) -> TimeInterval? {
        guard let deadline else { return nil }
        return deadline.timeIntervalSince(now)
    }
}

