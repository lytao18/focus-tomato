import Foundation
import SwiftData

/// 一次计时会话记录。统计全部由该表实时聚合，不额外存汇总字段。
@Model
public final class FocusSession {
    public var id: UUID = UUID()
    public var taskID: UUID?
    public var modeRaw: String = TimerMode.countdown.rawValue
    public var phaseRaw: String = SessionPhase.work.rawValue
    public var plannedSeconds: Int?
    public var actualSeconds: Int = 0
    public var startedAt: Date = Date()
    public var endedAt: Date = Date()
    public var pauseCount: Int = 0
    public var isCompleted: Bool = false
    public var isInterrupted: Bool = false
    /// 写入「专注」日历后回填的事件标识（去重与排查用）
    public var calendarEventID: String?
    public var createdAt: Date = Date()
    /// 用户编辑后的实际时长（秒），nil 表示未编辑，使用原始计算值
    public var editedActualSeconds: Int?
    /// 用户编辑后的开始时间
    public var editedStartedAt: Date?
    /// 用户编辑后的结束时间
    public var editedEndedAt: Date?

    public init(snapshot: SessionSnapshot) {
        self.id = snapshot.id
        self.taskID = snapshot.taskID
        self.modeRaw = snapshot.mode.rawValue
        self.phaseRaw = snapshot.phase.rawValue
        self.plannedSeconds = snapshot.plannedSeconds
        self.actualSeconds = snapshot.actualSeconds
        self.startedAt = snapshot.startedAt
        self.endedAt = snapshot.endedAt
        self.pauseCount = snapshot.pauseCount
        self.isCompleted = snapshot.isCompleted
        self.isInterrupted = snapshot.isInterrupted
        self.createdAt = Date()
    }

    public var mode: TimerMode { TimerMode(rawValue: modeRaw) ?? .countdown }
    public var phase: SessionPhase { SessionPhase(rawValue: phaseRaw) ?? .work }

    /// 实际时长（如果用户编辑过则使用编辑值，否则使用原始值）
    public var effectiveActualSeconds: Int {
        editedActualSeconds ?? actualSeconds
    }

    /// 实际开始时间（如果用户编辑过则使用编辑值，否则使用原始值）
    public var effectiveStartedAt: Date {
        editedStartedAt ?? startedAt
    }

    /// 实际结束时间（如果用户编辑过则使用编辑值，否则使用原始值）
    public var effectiveEndedAt: Date {
        editedEndedAt ?? endedAt
    }

    public var record: SessionRecord {
        SessionRecord(
            id: id,
            taskID: taskID,
            mode: mode,
            phase: phase,
            actualSeconds: effectiveActualSeconds,
            startedAt: effectiveStartedAt,
            endedAt: effectiveEndedAt,
            isCompleted: isCompleted,
            isInterrupted: isInterrupted
        )
    }
}
