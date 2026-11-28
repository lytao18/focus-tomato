import SwiftUI
import SwiftData
import FocusCore

struct TaskDetailView: View {
    let task: TaskItem
    let viewModel: TimerViewModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var sessions: [FocusSession]

    @State private var showEditor = false
    @State private var showStartSheet = false
    @State private var confirmDelete = false

    private var records: [SessionRecord] { sessions.map { $0.record } }

    private var stats: TaskStats {
        StatsAggregator.stats(records: records, taskID: task.id, now: Date())
    }

    private var todaySeconds: Int {
        StatsAggregator.todaySeconds(records: records, taskID: task.id, now: Date())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    metricGrid
                    deadlineRow
                    actionButtons
                    if !task.notes.isEmpty {
                        notesBlock
                    }
                    deleteButton
                }
                .padding(20)
            }
            .navigationTitle("事项详情")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("编辑") { showEditor = true }
                }
            }
            .sheet(isPresented: $showEditor) {
                TaskEditorView(task: task)
            }
            .sheet(isPresented: $showStartSheet) {
                StartSheet(viewModel: viewModel, initialTaskID: task.id)
            }
            .confirmationDialog("删除这个事项？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("删除", role: .destructive) { softDelete() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("历史专注记录会保留，仍可在统计里看到。")
            }
        }
        #if os(macOS)
        .frame(width: 560, height: 680)
        #endif
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if task.priority != .none {
                    Image(systemName: "flag.fill")
                        .foregroundStyle(priorityColor)
                }
                Text(task.title)
                    .font(.title2.weight(.semibold))
                if task.isCompleted {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            HStack(spacing: 10) {
                if todaySeconds > 0 {
                    Text("今日 \(DeadlineText.minutesText(todaySeconds))")
                }
                if task.estimatedPomodoros > 0 {
                    Text("番茄 \(task.completedPomodoros)/\(task.estimatedPomodoros)")
                }
                if task.targetSeconds > 0 {
                    Text("目标 \(DeadlineText.minutesText(task.targetSeconds))")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private var metricGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            metric(title: "累计专注", value: DeadlineText.minutesText(stats.totalSeconds), icon: "clock")
            metric(title: "总次数", value: "\(stats.sessionCount) 次", icon: "repeat")
            metric(title: "平均单次", value: DeadlineText.minutesText(stats.averageSeconds), icon: "chart.bar")
            metric(title: "番茄数", value: "\(stats.pomodoroCount) 个", icon: "timer")
            metric(title: "活跃天数", value: "\(stats.activeDays) 天", icon: "calendar")
            metric(title: "最长连续", value: "\(stats.longestStreak) 天", icon: "flame")
        }
    }

    private func metric(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private var deadlineRow: some View {
        Group {
            if let deadline = task.deadline {
                HStack {
                    Label("截止", systemImage: "flag.checkered")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(deadline.formatted(date: .abbreviated, time: .shortened))
                        .font(.footnote)
                    Spacer()
                    DeadlineRemainingText(deadline: deadline, font: .footnote.weight(.medium), showsDate: false)
                }
            }
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 12) {
            Button {
                showStartSheet = true
            } label: {
                Label("开始专项计时", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(viewModel.isActive)

            Button {
                task.isCompleted.toggle()
                task.completedAt = task.isCompleted ? Date() : nil
                try? context.save()
            } label: {
                Label(task.isCompleted ? "标记未完成" : "标记完成",
                      systemImage: task.isCompleted ? "arrow.uturn.backward" : "checkmark")
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private var notesBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("备注")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(task.notes)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private var deleteButton: some View {
        Button("删除事项", role: .destructive) {
            confirmDelete = true
        }
        .font(.footnote)
        .buttonStyle(.plain)
        .foregroundStyle(.red)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    private var priorityColor: Color {
        switch task.priority {
        case .none: return .secondary
        case .low: return .blue
        case .medium: return .orange
        case .high: return .red
        }
    }

    private func softDelete() {
        task.isDeleted = true
        try? context.save()
        dismiss()
    }
}
