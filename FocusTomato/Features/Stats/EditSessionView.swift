import SwiftUI
import SwiftData
import FocusCore

struct EditSessionView: View {
    let session: FocusSession
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var actualMinutes: Int
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var showingDeleteDialog = false

    init(session: FocusSession) {
        self.session = session
        _actualMinutes = State(initialValue: session.effectiveActualSeconds / 60)
        _startDate = State(initialValue: session.effectiveStartedAt)
        _endDate = State(initialValue: session.effectiveEndedAt)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    sessionInfoSection
                    durationSection
                    timeSection
                    previewSection
                    deleteButton
                }
                .padding(20)
            }
            .navigationTitle("编辑记录")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("保存") { saveChanges() }
                }
            }
            .confirmationDialog("删除记录", isPresented: $showingDeleteDialog, titleVisibility: .visible) {
                Button("删除", role: .destructive) { deleteSession() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("删除后此记录将从统计中移除。")
            }
        }
    }

    // MARK: - Sections

    private var sessionInfoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                phaseBadge
                Text(modeText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if session.editedActualSeconds != nil || session.editedStartedAt != nil || session.editedEndedAt != nil {
                    Text("已修改")
                        .font(.caption2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.2))
                        .foregroundStyle(.orange)
                        .cornerRadius(4)
                }
            }
            if let taskID = session.taskID {
                Text(taskName(for: taskID))
                    .font(.body)
                    .lineLimit(1)
            }
            Text("原始时长: \(session.actualSeconds / 60) 分钟")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    private var durationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("修改时长")
                .font(.headline)
            HStack {
                Button {
                    actualMinutes = max(1, actualMinutes - 5)
                } label: {
                    Image(systemName: "minus.circle")
                        .font(.title2)
                }
                Spacer()
                TextField("分钟", text: minutesBinding)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                Spacer()
                Button {
                    actualMinutes += 5
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.title2)
                }
            }
            Text("当前: \(actualMinutes) 分钟 (\(actualMinutes * 60) 秒)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    private var timeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("修改时间点")
                .font(.headline)

            HStack {
                Text("日期")
                    .frame(width: 80, alignment: .leading)
                DatePicker(
                    "",
                    selection: dateBinding,
                    displayedComponents: .date
                )
                .datePickerStyle(.compact)
                .labelsHidden()
            }

            HStack {
                Image(systemName: "clock")
                    .foregroundStyle(.secondary)
                Text("开始时间")
                    .frame(width: 80, alignment: .leading)
                DatePicker(
                    "",
                    selection: startTimeBinding,
                    displayedComponents: .hourAndMinute
                )
                .datePickerStyle(.compact)
                .labelsHidden()
            }

            HStack {
                Image(systemName: "clock.fill")
                    .foregroundStyle(.secondary)
                Text("结束时间")
                    .frame(width: 80, alignment: .leading)
                DatePicker(
                    "",
                    selection: endTimeBinding,
                    displayedComponents: .hourAndMinute
                )
                .datePickerStyle(.compact)
                .labelsHidden()
            }

            if durationSeconds <= 0 {
                Text("结束时间不能早于开始时间。")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(16)
        .background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("修改预览")
                .font(.headline)
            HStack {
                Text("时长")
                    .frame(width: 80, alignment: .leading)
                Text("\(previewMinutes) 分钟")
                    .foregroundStyle(.primary)
            }
            HStack {
                Text("开始")
                    .frame(width: 80, alignment: .leading)
                Text(formatDateTime(startDate))
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text("结束")
                    .frame(width: 80, alignment: .leading)
                Text(formatDateTime(endDate))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private var deleteButton: some View {
        Button("删除此记录", role: .destructive) {
            showingDeleteDialog = true
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Color.red.opacity(0.1))
        .foregroundColor(.red)
        .cornerRadius(12)
    }

    // MARK: - Helpers

    private var minutesBinding: Binding<String> {
        Binding(
            get: { String(actualMinutes) },
            set: { newValue in
                actualMinutes = Int(newValue.filter { $0.isNumber }) ?? actualMinutes
            }
        )
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { startDate },
            set: { newDate in
                startDate = newDate
                endDate = max(newDate, endDate)
            }
        )
    }

    private var startTimeBinding: Binding<Date> {
        Binding(
            get: { startDate },
            set: { newStart in
                startDate = newStart
                if endDate < newStart {
                    endDate = newStart
                }
            }
        )
    }

    private var endTimeBinding: Binding<Date> {
        Binding(
            get: { endDate },
            set: { newEnd in
                endDate = max(newEnd, startDate)
            }
        )
    }

    private var durationSeconds: Int {
        max(0, Int(endDate.timeIntervalSince(startDate)))
    }

    private var previewSeconds: Int {
        durationSeconds > 0 ? durationSeconds : actualMinutes * 60
    }

    private var previewMinutes: Int {
        previewSeconds / 60
    }

    private var phaseBadge: some View {
        Text(phaseText)
            .font(.caption2)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(phaseColor.opacity(0.2))
            .foregroundStyle(phaseColor)
            .cornerRadius(4)
    }

    private var phaseText: String {
        switch session.phase {
        case .work: return "专注"
        case .shortBreak: return "短休息"
        case .longBreak: return "长休息"
        }
    }

    private var phaseColor: Color {
        switch session.phase {
        case .work: return .blue
        case .shortBreak: return .green
        case .longBreak: return .orange
        }
    }

    private var modeText: String {
        switch session.mode {
        case .countdown: return "倒计时"
        case .stopwatch: return "正计时"
        }
    }

    private func taskName(for taskID: UUID) -> String {
        let fetch = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == taskID })
        if let task = try? context.fetch(fetch).first {
            return task.title
        }
        return "自由专注"
    }

    private func formatDateTime(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        return df.string(from: date)
    }

    private func saveChanges() {
        let oldStart = session.effectiveStartedAt
        let oldEnd = session.effectiveEndedAt
        let oldRange = max(0, Int(oldEnd.timeIntervalSince(oldStart)))

        let pickedRange = durationSeconds
        let minutesSeconds = actualMinutes * 60
        // 结束时间相对原区间挪动超过 1 分钟，视为用户手动改了时间，以时间区间为准
        let endMoved = abs(pickedRange - oldRange) > 60

        if endMoved {
            session.editedStartedAt = startDate
            session.editedEndedAt = endDate
            session.editedActualSeconds = pickedRange > 0 ? pickedRange : minutesSeconds
        } else {
            session.editedStartedAt = startDate
            session.editedEndedAt = Date(timeInterval: TimeInterval(minutesSeconds), since: startDate)
            session.editedActualSeconds = minutesSeconds
        }

        try? context.save()
        dismiss()
    }

    private func deleteSession() {
        context.delete(session)
        try? context.save()
        dismiss()
    }
}

#Preview {
    EditSessionView(session: FocusSession(snapshot: SessionSnapshot(
        id: UUID(),
        mode: .countdown,
        phase: .work,
        plannedSeconds: 1500,
        actualSeconds: 1520,
        startedAt: Calendar.current.date(byAdding: .hour, value: -3, to: Date())!,
        endedAt: Date(),
        pauseCount: 0,
        taskID: nil,
        isCompleted: true,
        isInterrupted: false
    )))
}
