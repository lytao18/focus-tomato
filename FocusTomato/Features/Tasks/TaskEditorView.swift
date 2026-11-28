import SwiftUI
import SwiftData
import FocusCore

struct TaskEditorView: View {
    /// nil 表示新建
    let task: TaskItem?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var allTasks: [TaskItem]

    @State private var title = ""
    @State private var notes = ""
    @State private var hasDeadline = false
    @State private var deadline = Date().addingTimeInterval(86400)
    @State private var estimate = 0
    @State private var priority: TaskPriority = .none
    @State private var targetMinutes = 0
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("事项名称", text: $title)

                    Picker("优先级", selection: $priority) {
                        ForEach(TaskPriority.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }

                    TextField("备注（可选）", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section("截止") {
                    Toggle("设置截止时间", isOn: $hasDeadline)
                    if hasDeadline {
                        DatePicker("截止时间", selection: $deadline)
                    }
                }

                Section("计划") {
                    Stepper("预估番茄：\(estimate) 个", value: $estimate, in: 0...30)
                    Stepper(
                        targetMinutes == 0 ? "专注目标：不设置" : "专注目标：\(targetMinutes) 分钟",
                        value: $targetMinutes,
                        in: 0...480,
                        step: 15
                    )
                }
            }
            .formStyle(.grouped)
            .navigationTitle(task == nil ? "新建事项" : "编辑事项")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear(perform: load)
        }
        #if os(macOS)
        .frame(width: 460, height: 520)
        #endif
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let task else { return }
        title = task.title
        notes = task.notes
        hasDeadline = task.deadline != nil
        if let existing = task.deadline { deadline = existing }
        estimate = task.estimatedPomodoros
        priority = task.priority
        targetMinutes = task.targetSeconds / 60
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        let target = task ?? TaskItem(
            title: trimmedTitle,
            sortOrder: (allTasks.filter { !$0.isDeleted }.map(\.sortOrder).max() ?? -1) + 1
        )
        if task == nil {
            context.insert(target)
        }

        target.title = trimmedTitle
        target.notes = notes
        target.deadline = hasDeadline ? deadline : nil
        target.estimatedPomodoros = estimate
        target.priority = priority
        target.targetSeconds = max(0, targetMinutes) * 60
        try? context.save()
        dismiss()
    }
}
