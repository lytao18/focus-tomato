import SwiftUI
import SwiftData
import Charts
import FocusCore

struct StatsView: View {

    @Query(sort: \FocusSession.startedAt, order: .reverse) private var sessions: [FocusSession]
    @Query private var tasks: [TaskItem]
    @Environment(\.modelContext) private var modelContext

    @State private var selectedDay: Date = Calendar.current.startOfDay(for: .now)
    @State private var selectedSessionForEdit: FocusSession?
    @State private var pendingDeleteID: UUID?
    @State private var showingDeleteConfirm = false
    @State private var isManaging = false

    private var records: [SessionRecord] { sessions.map { $0.record } }

    private var todaySummary: [TaskDaySummary] {
        StatsAggregator.dailyByTask(records: records, day: Date())
    }

    private var todaySeconds: Int {
        todaySummary.reduce(0) { $0 + $1.seconds }
    }

    private var todayPomodoroCount: Int {
        todaySummary.reduce(0) { $0 + $1.pomodoroCount }
    }

    private var todaySessionCount: Int {
        todaySummary.reduce(0) { $0 + $1.sessionCount }
    }

    private var weekSeries: [DayTotal] {
        StatsAggregator.stats(records: records, now: Date(), dailySeriesDays: 7).dailySeries
    }

    private var dailySummaries: [TaskDaySummary] {
        StatsAggregator.dailyByTask(records: records, day: selectedDay)
    }

    private func title(for taskID: UUID?) -> String {
        guard let taskID else { return "自由专注" }
        return tasks.first { $0.id == taskID }?.title ?? "已删除事项"
    }

    private var dailySessions: [FocusSession] {
        let calendar = Calendar.current
        return sessions.filter { calendar.isDate($0.startedAt, inSameDayAs: selectedDay) }
            .sorted { $0.startedAt > $1.startedAt }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    overviewCards
                    trendChart
                    dailySection
                    sessionListSection
                }
                .padding(20)
            }
            .navigationTitle("统计")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .sheet(item: $selectedSessionForEdit) { session in
                EditSessionView(session: session)
            }
            .confirmationDialog("删除记录", isPresented: $showingDeleteConfirm, titleVisibility: .visible) {
                deleteSessionByID
                cancelDelete
            } message: {
                Text("删除后此记录将从统计中移除。")
            }
        }
    }

    private var overviewCards: some View {
        HStack(spacing: 12) {
            card(title: "今日专注", value: DeadlineText.minutesText(todaySeconds), icon: "clock.fill")
            card(title: "今日番茄", value: "\(todayPomodoroCount) 个", icon: "timer")
            card(title: "今日次数", value: "\(todaySessionCount) 次", icon: "repeat")
        }
    }

    private func card(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private var trendChart: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("近 7 天专注")
                .font(.headline)

            Chart(weekSeries) { item in
                BarMark(
                    x: .value("日期", item.day, unit: .day),
                    y: .value("分钟", Double(item.seconds) / 60)
                )
                .foregroundStyle(Color.blue.gradient)
                .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.month().day(), centered: true)
                }
            }
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let minutes = value.as(Double.self) {
                            Text("\(Int(minutes))")
                        }
                    }
                }
            }
            .frame(height: 180)
        }
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private var dailySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("每日事项总结")
                    .font(.headline)
                Spacer()
                DatePicker(
                    "",
                    selection: $selectedDay,
                    in: ...Calendar.current.startOfDay(for: .now),
                    displayedComponents: .date
                )
                .labelsHidden()
                .datePickerStyle(.compact)
                #if os(macOS)
                .frame(width: 110)
                #endif
            }

            if dailySummaries.isEmpty {
                Text("这一天还没有专注记录。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(dailySummaries.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Divider() }
                        HStack(spacing: 12) {
                            Text(title(for: item.taskID))
                                .font(.body)
                                .lineLimit(1)
                            Spacer()
                            Text(DeadlineText.minutesText(item.seconds))
                                .font(.footnote.weight(.medium))
                                .monospacedDigit()
                            Text("\(item.sessionCount) 次")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Text("\(item.pomodoroCount) 番茄")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .padding(.vertical, 10)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private var sessionListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("本日记录")
                    .font(.headline)
                Spacer()
                if !dailySessions.isEmpty {
                    Button(isManaging ? "完成" : "管理") {
                        isManaging.toggle()
                    }
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                }
            }

            if dailySessions.isEmpty {
                Text("这一天还没有专注记录。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(dailySessions) { session in
                        sessionRow(for: session)
                        if session.id != dailySessions.last?.id { Divider() }
                    }
                }
            }
        }
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private func sessionRow(for session: FocusSession) -> some View {
        HStack(spacing: 12) {
            // 阶段标签
            VStack(alignment: .center) {
                Text(phaseIcon(for: session.phase))
                    .font(.title3)
                Text(phaseText(for: session.phase))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 50)

            // 信息
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title(for: session.taskID))
                        .font(.body)
                        .lineLimit(1)
                    if session.editedActualSeconds != nil || session.editedStartedAt != nil || session.editedEndedAt != nil {
                        Image(systemName: "pencil.circle.fill")
                            .foregroundStyle(.orange)
                            .font(.caption)
                    }
                }
                HStack(spacing: 8) {
                    Text(formatTime(session.effectiveStartedAt))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("→")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(formatTime(session.effectiveEndedAt))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            // 时长和操作
            VStack(alignment: .trailing, spacing: 4) {
                Text(DeadlineText.minutesText(session.effectiveActualSeconds))
                    .font(.headline)
                    .monospacedDigit()
                HStack(spacing: 8) {
                    if session.isCompleted {
                        Text("✓")
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else if session.isInterrupted {
                        Text("✗")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    if isManaging {
                        Button(action: { deleteSession(session) }) {
                            Image(systemName: "trash.fill")
                                .font(.caption)
                        }
                        .foregroundStyle(.red)
                    } else {
                        Button(action: { deleteSession(session) }) {
                            Image(systemName: "trash")
                                .font(.caption)
                        }
                        .foregroundStyle(.red)
                        .opacity(0.7)
                        Button(action: { selectedSessionForEdit = session }) {
                            Image(systemName: "pencil")
                                .font(.caption)
                        }
                        .foregroundStyle(Color.accentColor)
                        .opacity(0.7)
                    }
                }
            }
        }
        .padding(.vertical, 8)
    }

    private func phaseIcon(for phase: SessionPhase) -> String {
        switch phase {
        case .work: return "🍅"
        case .shortBreak: return "☕"
        case .longBreak: return "✈️"
        }
    }

    private func phaseText(for phase: SessionPhase) -> String {
        switch phase {
        case .work: return "专注"
        case .shortBreak: return "短休"
        case .longBreak: return "长休"
        }
    }

    private func formatTime(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df.string(from: date)
    }

    private func deleteSession(_ session: FocusSession) {
        pendingDeleteID = session.id
        showingDeleteConfirm = true
    }

    private var deleteSessionByID: some View {
        Button("删除", role: .destructive) {
            if let id = pendingDeleteID,
               let session = dailySessions.first(where: { $0.id == id }) {
                modelContext.delete(session)
                try? modelContext.save()
                pendingDeleteID = nil
                if dailySessions.isEmpty { isManaging = false }
            }
        }
    }

    private var cancelDelete: some View {
        Button("取消", role: .cancel) {
            pendingDeleteID = nil
        }
    }
}
