import SwiftUI
import SwiftData
import FocusCore

struct StartSheet: View {
    let viewModel: TimerViewModel
    /// 从事项详情进入时预选的事项
    var initialTaskID: UUID? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \TaskItem.sortOrder) private var tasks: [TaskItem]

    @State private var mode: TimerMode = .countdown
    @State private var minutes: Int = 25
    @State private var selectedTaskID: UUID?
    @State private var useDeadline = false
    @State private var newTaskTitle = ""
    @State private var loaded = false

    private var activeTasks: [TaskItem] {
        tasks.filter { !$0.isDeleted && !$0.isCompleted }
    }

    private var selectedTask: TaskItem? {
        activeTasks.first { $0.id == selectedTaskID }
    }

    private let presets = [15, 25, 45, 60]

    var body: some View {
        NavigationStack {
            Form {
                Section("模式") {
                    Picker("模式", selection: $mode) {
                        ForEach(TimerMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                if mode == .countdown {
                    Section("时长") {
                        HStack(spacing: 8) {
                            ForEach(presets, id: \.self) { preset in
                                Button("\(preset) 分") { minutes = preset }
                                    .buttonStyle(.bordered)
                                    .tint(minutes == preset ? Color.accentColor : nil)
                            }
                        }
                        Stepper("自定义：\(minutes) 分钟", value: $minutes, in: 5...180, step: 5)
                    }
                }

                Section("事项") {
                    Picker("关联事项", selection: $selectedTaskID) {
                        Text("自由专注").tag(nil as UUID?)
                        ForEach(activeTasks) { task in
                            Text(task.title).tag(Optional(task.id))
                        }
                    }

                    HStack {
                        TextField("新建事项", text: $newTaskTitle)
                        Button("添加") { addTask() }
                            .disabled(newTaskTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                if let task = selectedTask, let deadline = task.deadline {
                    Section("截止") {
                        Text(deadline.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                        Toggle("以截止时刻为终点", isOn: $useDeadline)
                    }
                }
            }
            .navigationTitle("开始专注")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("开始") {
                        UserDefaults.standard.set(mode.rawValue, forKey: "lastTimerMode")
                        viewModel.start(
                            mode: mode,
                            minutes: minutes,
                            task: selectedTask,
                            useDeadlineAsEnd: useDeadline
                        )
                        dismiss()
                    }
                }
            }
            .onAppear(perform: prepare)
        }
        #if os(macOS)
        .frame(width: 480, height: 560)
        #endif
    }

    private func prepare() {
        guard !loaded else { return }
        loaded = true

        minutes = viewModel.workMinutes
        if let raw = UserDefaults.standard.string(forKey: "lastTimerMode"),
           let saved = TimerMode(rawValue: raw) {
            mode = saved
        }
        if let initialTaskID {
            selectedTaskID = initialTaskID
            if let task = tasks.first(where: { $0.id == initialTaskID }), task.targetSeconds > 0 {
                minutes = max(5, task.targetSeconds / 60)
            }
        }
    }

    private func addTask() {
        let title = newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let task = TaskItem(title: title, sortOrder: activeTasks.count)
        context.insert(task)
        try? context.save()
        selectedTaskID = task.id
        newTaskTitle = ""
    }
}
