import SwiftUI
import SwiftData
import FocusCore

struct TaskListView: View {
    let viewModel: TimerViewModel

    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\TaskItem.sortOrder), SortDescriptor(\TaskItem.createdAt)])
    private var tasks: [TaskItem]
    @Query private var sessions: [FocusSession]

    @State private var showEditor = false
    @State private var detailTask: TaskItem?

    var body: some View {
        NavigationStack {
            List {
                if !todayTasks.isEmpty {
                    section("今日", taskList: todayTasks)
                }
                if !upcomingTasks.isEmpty {
                    section("即将到来", taskList: upcomingTasks)
                }
                if !noDeadlineTasks.isEmpty {
                    section("无截止", taskList: noDeadlineTasks)
                }
                if !completedTasks.isEmpty {
                    section("已完成", taskList: completedTasks)
                }
            }
            .listStyle(.inset)
            .overlay {
                if activeTasks.isEmpty && completedTasks.isEmpty {
                    ContentUnavailableView(
                        "还没有事项",
                        systemImage: "checklist",
                        description: Text("点右上角 + 新建，或直接在开始专注时随手建一个。")
                    )
                }
            }
            .navigationTitle("待办")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showEditor = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showEditor) {
                TaskEditorView(task: nil)
            }
            .sheet(item: $detailTask) { task in
                TaskDetailView(task: task, viewModel: viewModel)
            }
        }
    }

    // MARK: - 分组

    private var activeTasks: [TaskItem] {
        tasks.filter { !$0.isDeleted && !$0.isCompleted }
    }

    private var completedTasks: [TaskItem] {
        tasks.filter { !$0.isDeleted && $0.isCompleted }
            .sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
    }

    private var todayTasks: [TaskItem] {
        let startOfToday = Calendar.current.startOfDay(for: .now)
        let endOfToday = Calendar.current.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday
        return activeTasks
            .filter { task in
                guard let deadline = task.deadline else { return false }
                return deadline < endOfToday
            }
            .sorted(by: sortByDeadline)
    }

    private var upcomingTasks: [TaskItem] {
        let startOfToday = Calendar.current.startOfDay(for: .now)
        let endOfToday = Calendar.current.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday
        return activeTasks
            .filter { task in
                guard let deadline = task.deadline else { return false }
                return deadline >= endOfToday
            }
            .sorted(by: sortByDeadline)
    }

    private var noDeadlineTasks: [TaskItem] {
        activeTasks
            .filter { $0.deadline == nil }
            .sorted { lhs, rhs in
                if lhs.priorityRaw != rhs.priorityRaw { return lhs.priorityRaw > rhs.priorityRaw }
                if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
                return lhs.createdAt < rhs.createdAt
            }
    }

    private func sortByDeadline(_ lhs: TaskItem, _ rhs: TaskItem) -> Bool {
        let left = lhs.deadline ?? .distantFuture
        let right = rhs.deadline ?? .distantFuture
        if left != right { return left < right }
        return lhs.priorityRaw > rhs.priorityRaw
    }

    // MARK: - 今日统计

    private var todaySummaries: [UUID: TaskDaySummary] {
        let records = sessions.map { $0.record }
        let summary = StatsAggregator.dailyByTask(records: records, day: Date())
        var result: [UUID: TaskDaySummary] = [:]
        for item in summary {
            if let taskID = item.taskID { result[taskID] = item }
        }
        return result
    }

    // MARK: - 视图

    @ViewBuilder
    private func section(_ title: String, taskList: [TaskItem]) -> some View {
        Section {
            ForEach(taskList) { task in
                row(for: task)
                    .contentShape(Rectangle())
                    .onTapGesture { detailTask = task }
                    .contextMenu {
                        Button(task.isCompleted ? "标记未完成" : "标记完成") {
                            toggleCompletion(for: task)
                        }
                        Button("删除", role: .destructive) {
                            delete(task)
                        }
                    }
                    #if os(iOS)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) { delete(task) } label: {
                            Label("删除", systemImage: "trash")
                        }
                        Button { toggleCompletion(for: task) } label: {
                            Label(task.isCompleted ? "未完成" : "完成", systemImage: "checkmark")
                        }
                        .tint(.green)
                    }
                    #endif
            }
        } header: {
            HStack {
                Text(title)
                Spacer()
                Text("\(taskList.count)")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func row(for task: TaskItem) -> some View {
        HStack(spacing: 12) {
            Button {
                toggleCompletion(for: task)
            } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if task.priority != .none {
                        Image(systemName: "flag.fill")
                            .font(.caption2)
                            .foregroundStyle(priorityColor(task.priority))
                    }
                    Text(task.title)
                        .font(.body)
                        .strikethrough(task.isCompleted)
                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                        .lineLimit(1)
                }
                if let summary = todaySummaries[task.id], summary.seconds > 0 {
                    Text("今日 \(DeadlineText.minutesText(summary.seconds)) · \(summary.pomodoroCount) 番茄")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                if let deadline = task.deadline, !task.isCompleted {
                    DeadlineRemainingText(deadline: deadline)
                }
                if task.estimatedPomodoros > 0 {
                    Text("\(task.completedPomodoros)/\(task.estimatedPomodoros) 番茄")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func priorityColor(_ priority: TaskPriority) -> Color {
        switch priority {
        case .none: return .secondary
        case .low: return .blue
        case .medium: return .orange
        case .high: return .red
        }
    }

    // MARK: - 操作

    private func toggleCompletion(for task: TaskItem) {
        task.isCompleted.toggle()
        task.completedAt = task.isCompleted ? Date() : nil
        try? context.save()
    }

    private func delete(_ task: TaskItem) {
        // 软删除：会话记录仍能通过 taskID 对应到事项标题
        task.isDeleted = true
        try? context.save()
    }
}
