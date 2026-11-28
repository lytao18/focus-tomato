import SwiftUI
import SwiftData
import FocusCore

/// 学期设置：名称、第一周周一、总周数、每节作息时间（全字段可编辑）
struct SemesterSettingsView: View {
    let semester: Semester?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var allSlots: [PeriodSlot]
    @Query private var courses: [Course]

    @State private var name = ""
    @State private var firstWeekMonday = Date()
    @State private var totalWeeks = 16
    @State private var periods: [PeriodDraft] = []
    @State private var syncCourseTimes = true
    @State private var loaded = false

    struct PeriodDraft: Identifiable, Equatable {
        var id = UUID()
        var index: Int
        var startMinutes: Int
        var endMinutes: Int
        var source: PeriodSource

        var label: String { "第 \(index) 节" }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("学期") {
                    TextField("学期名称，如 2026 秋季", text: $name)
                    DatePicker("第 1 周周一", selection: $firstWeekMonday, displayedComponents: .date)
                    Stepper("总周数：\(totalWeeks) 周", value: $totalWeeks, in: 1...30)
                }

                Section {
                    ForEach($periods) { $period in
                        HStack(spacing: 8) {
                            Text(period.label)
                                .font(.footnote)
                                .frame(width: 56, alignment: .leading)
                            DatePicker(
                                "",
                                selection: binding(for: $period.startMinutes),
                                displayedComponents: .hourAndMinute
                            )
                            .labelsHidden()
                            Text("–")
                                .foregroundStyle(.secondary)
                            DatePicker(
                                "",
                                selection: binding(for: $period.endMinutes),
                                displayedComponents: .hourAndMinute
                            )
                            .labelsHidden()
                            Spacer()
                            Button {
                                remove(period)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Button {
                        addPeriod()
                    } label: {
                        Label("添加一节", systemImage: "plus")
                    }
                } header: {
                    Text("作息时间")
                } footer: {
                    Toggle("保存后按新作息刷新本学期课程时间", isOn: $syncCourseTimes)
                    Text("时间以课表为准；OCR 没识别到时间的节次会先用默认值，导入前请核对。")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(semester == nil ? "新建学期" : "学期设置")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear(perform: load)
        }
        #if os(macOS)
        .frame(width: 520, height: 640)
        #endif
    }

    private func load() {
        guard !loaded else { return }
        loaded = true

        if let semester {
            name = semester.name
            firstWeekMonday = semester.firstWeekMonday
            totalWeeks = semester.totalWeeks
        } else {
            name = "2026 秋季"
            firstWeekMonday = Self.upcomingMonday()
            totalWeeks = 16
        }

        let stored = allSlots
            .filter { $0.semesterID == semester?.id }
            .sorted { $0.index < $1.index }

        if stored.isEmpty {
            periods = TimetableParser.defaultPeriods().map {
                PeriodDraft(index: $0.index, startMinutes: $0.startMinutes, endMinutes: $0.endMinutes, source: $0.source)
            }
        } else {
            periods = stored.map {
                PeriodDraft(index: $0.index, startMinutes: $0.startMinutes, endMinutes: $0.endMinutes, source: $0.source)
            }
        }
    }

    private func addPeriod() {
        let lastEnd = periods.last?.endMinutes ?? 8 * 60
        let index = (periods.last?.index ?? 0) + 1
        periods.append(
            PeriodDraft(index: index, startMinutes: lastEnd + 10, endMinutes: lastEnd + 55, source: .manual)
        )
    }

    private func remove(_ period: PeriodDraft) {
        periods.removeAll { $0.id == period.id }
        for index in periods.indices {
            periods[index].index = index + 1
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let target: Semester
        if let semester {
            target = semester
        } else {
            target = Semester()
            context.insert(target)
        }

        target.name = trimmed
        target.firstWeekMonday = Calendar.current.startOfDay(for: firstWeekMonday)
        target.totalWeeks = totalWeeks
        target.isActive = true

        // 本学期旧节次先清掉，再按新表重建
        for slot in allSlots where slot.semesterID == target.id {
            context.delete(slot)
        }
        var inserted: [PeriodSlot] = []
        for period in periods {
            let slot = PeriodSlot(
                semesterID: target.id,
                index: period.index,
                startMinutes: period.startMinutes,
                endMinutes: period.endMinutes,
                source: period.source
            )
            context.insert(slot)
            inserted.append(slot)
        }

        if syncCourseTimes {
            let byIndex = Dictionary(uniqueKeysWithValues: inserted.map { ($0.index, $0) })
            for course in courses where course.semesterID == target.id && !course.isDeleted {
                if let start = byIndex[course.periodStart] {
                    course.startMinutes = start.startMinutes
                }
                if let end = byIndex[course.periodEnd] {
                    course.endMinutes = max(course.startMinutes + 5, end.endMinutes)
                }
            }
        }

        try? context.save()
        dismiss()
    }

    // MARK: - 分钟与 Date 互转

    private func binding(for minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { Self.referenceDate(minutes: minutes.wrappedValue) },
            set: { minutes.wrappedValue = Self.minutesOfDay(from: $0) }
        )
    }

    private static func referenceDate(minutes: Int) -> Date {
        var components = DateComponents()
        components.year = 2000
        components.month = 1
        components.day = 1
        components.hour = max(0, min(1439, minutes)) / 60
        components.minute = max(0, min(1439, minutes)) % 60
        return Calendar.current.date(from: components) ?? Date()
    }

    private static func minutesOfDay(from date: Date) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    static func upcomingMonday() -> Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let weekday = calendar.component(.weekday, from: today) // 1 = 周日
        let offset = weekday == 2 ? 0 : (9 - weekday) % 7
        return calendar.date(byAdding: .day, value: offset, to: today) ?? today
    }
}
