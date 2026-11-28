import SwiftUI
import SwiftData
import Charts
import FocusCore

struct StatsView: View {

    @Query(sort: \FocusSession.startedAt, order: .reverse) private var sessions: [FocusSession]
    @Query private var tasks: [TaskItem]

    @State private var selectedDay: Date = Calendar.current.startOfDay(for: .now)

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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    overviewCards
                    trendChart
                    dailySection
                }
                .padding(20)
            }
            .navigationTitle("统计")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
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
                .foregroundStyle(Color.accentColor.gradient)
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
}
