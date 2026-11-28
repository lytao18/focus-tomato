import Foundation

/// 计时模式：倒计时 / 正计时
public enum TimerMode: String, Codable, CaseIterable, Sendable {
    case countdown
    case stopwatch

    public var displayName: String {
        switch self {
        case .countdown: return "倒计时"
        case .stopwatch: return "正计时"
        }
    }
}

/// 会话阶段
public enum SessionPhase: String, Codable, CaseIterable, Sendable {
    case work
    case shortBreak
    case longBreak

    public var displayName: String {
        switch self {
        case .work: return "专注"
        case .shortBreak: return "短休息"
        case .longBreak: return "长休息"
        }
    }
}

public enum TimerState: String, Sendable {
    case idle
    case running
    case paused
    case finished
    case abandoned
}

public enum FinishReason: String, Sendable {
    case completed
    case stopped
    case skipped
    case abandoned
}

/// 一次计时的配置
public struct TimerConfig: Sendable {
    public var mode: TimerMode
    public var phase: SessionPhase
    /// 倒计时必填；正计时为 nil
    public var plannedSeconds: Int?
    public var taskID: UUID?
    /// 可选：以截止时刻为终点
    public var deadline: Date?
    public var autoContinue: Bool

    public var workSeconds: Int
    public var shortBreakSeconds: Int
    public var longBreakSeconds: Int
    public var longBreakEvery: Int

    public init(
        mode: TimerMode = .countdown,
        phase: SessionPhase = .work,
        plannedSeconds: Int? = 1500,
        taskID: UUID? = nil,
        deadline: Date? = nil,
        autoContinue: Bool = true,
        workSeconds: Int = 1500,
        shortBreakSeconds: Int = 300,
        longBreakSeconds: Int = 900,
        longBreakEvery: Int = 4
    ) {
        self.mode = mode
        self.phase = phase
        self.plannedSeconds = plannedSeconds
        self.taskID = taskID
        self.deadline = deadline
        self.autoContinue = autoContinue
        self.workSeconds = workSeconds
        self.shortBreakSeconds = shortBreakSeconds
        self.longBreakSeconds = longBreakSeconds
        self.longBreakEvery = longBreakEvery
    }
}

/// 一次会话结束后产出的不可变快照，用于落库
public struct SessionSnapshot: Sendable, Identifiable {
    public let id: UUID
    public let mode: TimerMode
    public let phase: SessionPhase
    public let plannedSeconds: Int?
    public let actualSeconds: Int
    public let startedAt: Date
    public let endedAt: Date
    public let pauseCount: Int
    public let taskID: UUID?
    public let isCompleted: Bool
    public let isInterrupted: Bool

    public init(
        id: UUID = UUID(),
        mode: TimerMode,
        phase: SessionPhase,
        plannedSeconds: Int?,
        actualSeconds: Int,
        startedAt: Date,
        endedAt: Date,
        pauseCount: Int,
        taskID: UUID?,
        isCompleted: Bool,
        isInterrupted: Bool
    ) {
        self.id = id
        self.mode = mode
        self.phase = phase
        self.plannedSeconds = plannedSeconds
        self.actualSeconds = actualSeconds
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.pauseCount = pauseCount
        self.taskID = taskID
        self.isCompleted = isCompleted
        self.isInterrupted = isInterrupted
    }

    /// 是否计入番茄数：只有倒计时工作阶段自然到点才算
    public var countsAsPomodoro: Bool {
        mode == .countdown && phase == .work && isCompleted
    }
}
