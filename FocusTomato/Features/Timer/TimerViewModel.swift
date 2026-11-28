import Foundation
import SwiftData
import Observation
import FocusCore

@MainActor
@Observable
final class TimerViewModel {

    private let context: ModelContext
    private(set) var engine: FocusTimerEngine
    private var clockTask: Task<Void, Never>?

    var now: Date = .now
    var taskTitle: String = "自由专注"
    var activeTaskID: UUID?
    var deadline: Date?

    var todayFocusSeconds: Int = 0
    var todayPomodoroCount: Int = 0
    var lastSnapshot: SessionSnapshot?

    var workMinutes: Int = 25
    var shortBreakMinutes: Int = 5
    var longBreakMinutes: Int = 15
    var longBreakEvery: Int = 4
    var autoContinue: Bool = true

    init(context: ModelContext) {
        self.context = context
        self.engine = FocusTimerEngine(config: TimerConfig())
        reloadSettings()
        applySettingsToEngine()
        refreshToday()
    }

    // MARK: - 只读派生值

    var state: TimerState { engine.state }
    var mode: TimerMode { engine.config.mode }
    var phase: SessionPhase { engine.config.phase }
    var isActive: Bool { engine.isActive }
    var isPaused: Bool { engine.isPaused }

    var phaseText: String {
        switch engine.config.phase {
        case .work: return engine.config.mode == .countdown ? "倒计时" : "正计时"
        case .shortBreak: return "短休息"
        case .longBreak: return "长休息"
        }
    }

    var displayText: String {
        if let remaining = engine.remaining(now: now) {
            return Self.format(seconds: Int(remaining.rounded(.up)), padHours: false)
        }
        return Self.format(seconds: Int(engine.elapsed(now: now).rounded()), padHours: true)
    }

    var progress: Double {
        if engine.config.mode == .countdown, let planned = engine.effectivePlanned(now: now), planned > 0 {
            return min(1, max(0, engine.elapsed(now: now) / Double(planned)))
        }
        let elapsed = engine.elapsed(now: now)
        return (elapsed.truncatingRemainder(dividingBy: 3600)) / 3600
    }

    var deadlineText: String? {
        guard let deadline else { return nil }
        let interval = deadline.timeIntervalSince(now)
        if interval < 0 {
            return "已逾期 " + Self.formatDuration(-interval)
        }
        return "距截止 " + Self.formatDuration(interval)
    }

    var menuBarLabel: String {
        guard isActive else { return "专注番茄" }
        return displayText
    }

    var todaySummaryText: String {
        "今日 \(todayFocusSeconds / 60) 分钟 · \(todayPomodoroCount) 番茄"
    }

    // MARK: - 时钟

    func startClock() {
        guard clockTask == nil else { return }
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.tick()
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    func stopClock() {
        clockTask?.cancel()
        clockTask = nil
    }

    private func tick() {
        now = Date()
        if let snapshot = engine.tick(now: now) {
            persist(snapshot)
            engine.beginNextPhase()
            if autoContinue, engine.config.mode == .countdown {
                _ = engine.start(at: Date())
                scheduleNotification()
            } else {
                NotificationScheduler.shared.cancelEnd()
            }
        }
    }

    // MARK: - 控制

    func start(mode: TimerMode, minutes: Int, task: TaskItem?, useDeadlineAsEnd: Bool) {
        var config = engine.config
        config.mode = mode
        config.phase = .work
        config.taskID = task?.id
        config.deadline = useDeadlineAsEnd ? task?.deadline : nil
        config.autoContinue = autoContinue
        config.workSeconds = max(1, minutes) * 60
        config.shortBreakSeconds = shortBreakMinutes * 60
        config.longBreakSeconds = longBreakMinutes * 60
        config.longBreakEvery = longBreakEvery
        config.plannedSeconds = (mode == .countdown) ? max(1, minutes) * 60 : nil

        taskTitle = task?.title ?? "自由专注"
        activeTaskID = task?.id
        deadline = task?.deadline

        engine.update(config: config)
        engine.start(at: Date())
        now = Date()
        lastSnapshot = nil
        scheduleNotification()
        Task { _ = await NotificationScheduler.shared.requestAuthorization() }
    }

    func togglePause() {
        let date = Date()
        if engine.isRunning {
            engine.pause(at: date)
            NotificationScheduler.shared.cancelEnd()
        } else if engine.isPaused {
            engine.resume(at: date)
            scheduleNotification()
        }
        now = date
    }

    func stopOrFinish() {
        guard let snapshot = engine.stop(now: Date()) else { return }
        persist(snapshot)
        engine.resetToWork()
        NotificationScheduler.shared.cancelEnd()
        now = Date()
    }

    func abandon() {
        guard let snapshot = engine.abandon(now: Date()) else { return }
        persist(snapshot)
        engine.resetToWork()
        NotificationScheduler.shared.cancelEnd()
        now = Date()
    }

    func skipPhase() {
        guard let snapshot = engine.skip(now: Date()) else { return }
        persist(snapshot)
        engine.beginNextPhase()
        if autoContinue, engine.config.mode == .countdown {
            _ = engine.start(at: Date())
            scheduleNotification()
        } else {
            NotificationScheduler.shared.cancelEnd()
        }
        now = Date()
    }

    // MARK: - 设置

    func reloadSettings() {
        let defaults = UserDefaults.standard
        workMinutes = defaults.object(forKey: "workMinutes") as? Int ?? 25
        shortBreakMinutes = defaults.object(forKey: "shortBreakMinutes") as? Int ?? 5
        longBreakMinutes = defaults.object(forKey: "longBreakMinutes") as? Int ?? 15
        longBreakEvery = defaults.object(forKey: "longBreakEvery") as? Int ?? 4
        autoContinue = defaults.object(forKey: "autoContinue") as? Bool ?? true
        applySettingsToEngine()
    }

    private func applySettingsToEngine() {
        var config = engine.config
        config.workSeconds = workMinutes * 60
        config.shortBreakSeconds = shortBreakMinutes * 60
        config.longBreakSeconds = longBreakMinutes * 60
        config.longBreakEvery = longBreakEvery
        config.autoContinue = autoContinue
        if !engine.isActive, config.mode == .countdown, config.phase == .work {
            config.plannedSeconds = config.workSeconds
        }
        engine.update(config: config)
    }

    // MARK: - 持久化与统计

    private func persist(_ snapshot: SessionSnapshot) {
        let session = FocusSession(snapshot: snapshot)
        context.insert(session)
        try? context.save()
        if snapshot.countsAsPomodoro, let taskID = snapshot.taskID {
            incrementPomodoro(for: taskID)
        }
        exportToCalendarIfNeeded(session: session, snapshot: snapshot)
        lastSnapshot = snapshot
        refreshToday()
    }

    /// 工作会话（未中断、至少 1 分钟）写入「专注」日历；写完回填事件 ID
    private func exportToCalendarIfNeeded(session: FocusSession, snapshot: SessionSnapshot) {
        guard snapshot.phase == .work, !snapshot.isInterrupted, snapshot.actualSeconds >= 60 else { return }
        let service = CalendarService.shared
        guard service.writeEnabled, service.isAuthorized else { return }

        let sessionID = snapshot.id
        let title = taskTitle
        let start = snapshot.startedAt
        let end = snapshot.endedAt
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let eventID = service.exportWorkSession(sessionID: sessionID, title: title, start: start, end: end) {
                session.calendarEventID = eventID
                try? self.context.save()
            }
        }
    }

    private func incrementPomodoro(for taskID: UUID) {
        let tasks = (try? context.fetch(FetchDescriptor<TaskItem>())) ?? []
        guard let task = tasks.first(where: { $0.id == taskID }) else { return }
        task.completedPomodoros += 1
        try? context.save()
    }

    func refreshToday() {
        let sessions = (try? context.fetch(FetchDescriptor<FocusSession>())) ?? []
        let records = sessions.map { $0.record }
        todayFocusSeconds = StatsAggregator.todaySeconds(records: records, now: Date())
        todayPomodoroCount = records.filter {
            $0.phase == .work && $0.mode == .countdown && $0.isCompleted
                && Calendar.current.isDate($0.startedAt, inSameDayAs: Date())
        }.count
    }

    // MARK: - 通知

    private func scheduleNotification() {
        guard engine.config.mode == .countdown,
              let remaining = engine.remaining(now: Date()), remaining > 0 else { return }
        let isWork = engine.config.phase == .work
        NotificationScheduler.shared.scheduleEnd(
            after: remaining,
            title: isWork ? "专注结束" : "休息结束",
            body: isWork ? "起来活动一下，进入休息。" : "休息结束，可以开始下一轮专注了。"
        )
    }

    // MARK: - 格式化

    static func format(seconds: Int, padHours: Bool) -> String {
        let total = max(0, seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 || padHours {
            return String(format: "%02d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    static func formatDuration(_ interval: TimeInterval) -> String {
        let total = Int(abs(interval))
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        if days > 0 { return "\(days) 天 \(hours) 小时" }
        if hours > 0 { return "\(hours) 小时 \(minutes) 分钟" }
        return "\(minutes) 分钟"
    }
}
