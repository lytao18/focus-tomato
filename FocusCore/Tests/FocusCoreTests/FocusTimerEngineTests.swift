import XCTest
@testable import FocusCore

final class FocusTimerEngineTests: XCTestCase {

    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeEngine(
        mode: TimerMode = .countdown,
        planned: Int? = 1500,
        work: Int = 1500,
        short: Int = 300,
        long: Int = 900,
        every: Int = 4,
        deadline: Date? = nil,
        autoContinue: Bool = true
    ) -> FocusTimerEngine {
        FocusTimerEngine(config: TimerConfig(
            mode: mode,
            phase: .work,
            plannedSeconds: mode == .stopwatch ? nil : planned,
            deadline: deadline,
            autoContinue: autoContinue,
            workSeconds: work,
            shortBreakSeconds: short,
            longBreakSeconds: long,
            longBreakEvery: every
        ))
    }

    // 1. 初始状态
    func testInitialRemaining() {
        let engine = makeEngine()
        XCTAssertEqual(engine.state, .idle)
        XCTAssertEqual(engine.remaining(now: base) ?? -1, 1500, accuracy: 0.1)
    }

    // 2. start 后剩余递减
    func testRemainingDecreases() {
        let engine = makeEngine()
        engine.start(at: base)
        XCTAssertEqual(engine.state, .running)
        XCTAssertEqual(engine.remaining(now: base.addingTimeInterval(100)) ?? -1, 1400, accuracy: 0.1)
    }

    // 3. 暂停后剩余冻结
    func testPauseFreezesRemaining() {
        let engine = makeEngine()
        engine.start(at: base)
        engine.pause(at: base.addingTimeInterval(60))
        XCTAssertEqual(engine.state, .paused)
        XCTAssertEqual(engine.remaining(now: base.addingTimeInterval(660)) ?? -1, 1440, accuracy: 0.1)
    }

    // 4. 继续后从冻结处接着走
    func testResumeContinues() {
        let engine = makeEngine()
        engine.start(at: base)
        engine.pause(at: base.addingTimeInterval(60))
        engine.resume(at: base.addingTimeInterval(600))
        XCTAssertEqual(engine.remaining(now: base.addingTimeInterval(660)) ?? -1, 1380, accuracy: 0.1)
    }

    // 5. 倒计时到点完成，番茄 +1
    func testCountdownCompletes() {
        let engine = makeEngine()
        engine.start(at: base)
        let snapshot = engine.tick(now: base.addingTimeInterval(1500))
        XCTAssertNotNil(snapshot)
        XCTAssertEqual(snapshot?.isCompleted, true)
        XCTAssertEqual(snapshot?.countsAsPomodoro, true)
        XCTAssertEqual(engine.completedWorkCount, 1)
        XCTAssertEqual(engine.state, .finished)
    }

    // 6. 第 4 个工作阶段后进入长休息
    func testLongBreakAfterFourCycles() {
        let engine = makeEngine(planned: 100, work: 100, short: 10, long: 20, every: 4)
        for index in 0..<4 {
            engine.resetToWork()
            let start = base.addingTimeInterval(Double(index) * 1000)
            engine.start(at: start)
            XCTAssertNotNil(engine.tick(now: start.addingTimeInterval(100)))
            engine.beginNextPhase()
        }
        XCTAssertEqual(engine.config.phase, .longBreak)
        XCTAssertEqual(engine.config.plannedSeconds, 20)
    }

    // 7. 跳过不计完成
    func testSkipDoesNotCount() {
        let engine = makeEngine()
        engine.start(at: base)
        let snapshot = engine.skip(now: base.addingTimeInterval(50))
        XCTAssertNotNil(snapshot)
        XCTAssertEqual(snapshot?.isCompleted, false)
        XCTAssertEqual(engine.completedWorkCount, 0)
        engine.beginNextPhase()
        XCTAssertEqual(engine.config.phase, .shortBreak)
    }

    // 8. 放弃记为中断
    func testAbandonMarksInterrupted() {
        let engine = makeEngine()
        engine.start(at: base)
        let snapshot = engine.abandon(now: base.addingTimeInterval(50))
        XCTAssertEqual(snapshot?.isInterrupted, true)
        XCTAssertEqual(snapshot?.isCompleted, false)
        XCTAssertEqual(engine.state, .abandoned)
        XCTAssertEqual(engine.completedWorkCount, 0)
    }

    // 9. 正计时没有剩余时间，elapsed 累加
    func testStopwatchElapsed() {
        let engine = makeEngine(mode: .stopwatch)
        engine.start(at: base)
        XCTAssertNil(engine.remaining(now: base.addingTimeInterval(100)))
        XCTAssertEqual(engine.elapsed(now: base.addingTimeInterval(100)), 100, accuracy: 0.1)
        XCTAssertNil(engine.tick(now: base.addingTimeInterval(10000)))
    }

    // 10. 正计时手动结束：时长入库，番茄不变
    func testStopwatchStop() {
        let engine = makeEngine(mode: .stopwatch)
        engine.start(at: base)
        let snapshot = engine.stop(now: base.addingTimeInterval(600))
        XCTAssertNotNil(snapshot)
        XCTAssertEqual(snapshot?.actualSeconds, 600)
        XCTAssertEqual(snapshot?.isCompleted, true)
        XCTAssertEqual(snapshot?.countsAsPomodoro, false)
        XCTAssertEqual(engine.completedWorkCount, 0)
    }

    // 11. 截止终点压缩上限
    func testDeadlineCapsPlanned() {
        let engine = makeEngine(deadline: base.addingTimeInterval(600))
        XCTAssertEqual(engine.effectivePlanned(now: base), 600)
        XCTAssertEqual(engine.remaining(now: base) ?? -1, 600, accuracy: 0.1)
    }

    // 12. 时间跳变/跨天不为负
    func testTimeJumpDoesNotGoNegative() {
        let engine = makeEngine()
        engine.start(at: base)
        XCTAssertEqual(engine.elapsed(now: base.addingTimeInterval(-100)), 0)
        XCTAssertEqual(engine.remaining(now: base.addingTimeInterval(-100)) ?? -1, 1500, accuracy: 0.1)
        let snapshot = engine.tick(now: base.addingTimeInterval(86_400))
        XCTAssertNotNil(snapshot)
        XCTAssertGreaterThanOrEqual(snapshot?.actualSeconds ?? -1, 0)
    }
}
