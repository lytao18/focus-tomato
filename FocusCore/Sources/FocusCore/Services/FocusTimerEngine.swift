import Foundation

/// 计时状态机（纯逻辑，不依赖 UI / 持久化 / 通知）
/// 以绝对时间戳计算，切后台、锁屏、跨天后回到前台重新计算也不会漂移。
public final class FocusTimerEngine {

    public private(set) var config: TimerConfig
    public private(set) var state: TimerState = .idle
    /// 已完成的倒计时工作阶段数量，用于判断长休息
    public private(set) var completedWorkCount: Int = 0

    private var accumulated: TimeInterval = 0
    private var segmentStartedAt: Date?
    private var sessionStart: Date?
    private var pauseCount: Int = 0

    public init(config: TimerConfig = TimerConfig()) {
        self.config = config
    }

    // MARK: - 状态

    public var isRunning: Bool { state == .running }
    public var isPaused: Bool { state == .paused }
    public var isActive: Bool { state == .running || state == .paused }

    /// 空闲时可更新配置（例如切换模式、改时长）
    public func update(config: TimerConfig) {
        guard !isActive else { return }
        self.config = config
        if state == .finished || state == .abandoned {
            state = .idle
        }
    }

    // MARK: - 时间计算

    public func elapsed(now: Date) -> TimeInterval {
        var total = accumulated
        if state == .running, let start = segmentStartedAt {
            total += max(0, now.timeIntervalSince(start))
        }
        return max(0, total)
    }

    public func deadlineRemaining(now: Date) -> TimeInterval? {
        guard let deadline = config.deadline else { return nil }
        return deadline.timeIntervalSince(now)
    }

    /// 倒计时的实际计划时长：勾选了截止终点时取 min(设定时长, 距截止剩余)
    public func effectivePlanned(now: Date) -> Int? {
        guard config.mode == .countdown else { return nil }
        var planned = Double(config.plannedSeconds ?? 0)
        if config.phase == .work, let dr = deadlineRemaining(now: now), dr > 0 {
            planned = min(planned, max(60, dr))
        }
        return max(0, Int(planned))
    }

    /// 倒计时返回剩余秒数；正计时返回 nil
    public func remaining(now: Date) -> TimeInterval? {
        guard config.mode == .countdown, let planned = effectivePlanned(now: now) else { return nil }
        return max(0, Double(planned) - elapsed(now: now))
    }

    // MARK: - 控制

    @discardableResult
    public func start(at date: Date) -> Bool {
        guard !isActive else { return false }
        state = .running
        sessionStart = date
        segmentStartedAt = date
        accumulated = 0
        pauseCount = 0
        return true
    }

    public func pause(at date: Date) {
        guard state == .running, let segmentStart = segmentStartedAt else { return }
        accumulated += max(0, date.timeIntervalSince(segmentStart))
        segmentStartedAt = nil
        state = .paused
        pauseCount += 1
    }

    public func resume(at date: Date) {
        guard state == .paused else { return }
        segmentStartedAt = date
        state = .running
    }

    /// 倒计时自然到点。正计时永远返回 nil。
    public func tick(now: Date) -> SessionSnapshot? {
        guard state == .running, config.mode == .countdown else { return nil }
        guard let remaining = remaining(now: now), remaining <= 0 else { return nil }
        return finish(at: now, completed: true, interrupted: false)
    }

    /// 手动结束（正计时点击“结束并记录”即算完成）
    public func stop(now: Date) -> SessionSnapshot? {
        guard isActive else { return nil }
        let completed = (config.mode == .stopwatch)
        return finish(at: now, completed: completed, interrupted: false)
    }

    /// 跳过当前阶段，不算完成
    public func skip(now: Date) -> SessionSnapshot? {
        guard isActive else { return nil }
        return finish(at: now, completed: false, interrupted: false)
    }

    /// 放弃，记为中断
    public func abandon(now: Date) -> SessionSnapshot? {
        guard isActive else { return nil }
        return finish(at: now, completed: false, interrupted: true)
    }

    private func finish(at date: Date, completed: Bool, interrupted: Bool) -> SessionSnapshot {
        let actual = Int(elapsed(now: date).rounded())
        let start = sessionStart ?? date
        let snapshot = SessionSnapshot(
            mode: config.mode,
            phase: config.phase,
            plannedSeconds: config.plannedSeconds,
            actualSeconds: actual,
            startedAt: start,
            endedAt: date,
            pauseCount: pauseCount,
            taskID: config.taskID,
            isCompleted: completed,
            isInterrupted: interrupted
        )

        if completed && config.mode == .countdown && config.phase == .work {
            completedWorkCount += 1
        }

        state = interrupted ? .abandoned : .finished
        accumulated = 0
        segmentStartedAt = nil
        sessionStart = nil
        return snapshot
    }

    // MARK: - 阶段流转

    /// 结束一次会话后调用：决定进入休息还是下一轮工作。
    /// 正计时不进入休息，只回到工作阶段的空闲状态。
    public func beginNextPhase() {
        guard state == .finished || state == .abandoned else { return }

        if config.mode == .stopwatch {
            config.phase = .work
            config.plannedSeconds = nil
            state = .idle
            return
        }

        if config.phase == .work {
            let every = max(1, config.longBreakEvery)
            let isLong = completedWorkCount > 0 && completedWorkCount % every == 0
            config.phase = isLong ? .longBreak : .shortBreak
            config.plannedSeconds = isLong ? config.longBreakSeconds : config.shortBreakSeconds
        } else {
            config.phase = .work
            config.plannedSeconds = config.workSeconds
        }
        state = .idle
    }

    /// 回到当前阶段的空闲状态，不改变阶段与时长
    public func resetToIdle() {
        state = .idle
        accumulated = 0
        segmentStartedAt = nil
        sessionStart = nil
        pauseCount = 0
    }

    /// 用户手动重置到工作阶段（例如新的一天重新开始）
    public func resetToWork() {
        state = .idle
        accumulated = 0
        segmentStartedAt = nil
        sessionStart = nil
        pauseCount = 0
        config.phase = .work
        config.plannedSeconds = config.mode == .countdown ? config.workSeconds : nil
    }

    public func resetCycle() {
        completedWorkCount = 0
        resetToWork()
    }
}
