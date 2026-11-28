import SwiftUI
import SwiftData
import FocusCore

struct CourseEditorView: View {
    let semester: Semester
    /// nil 表示新建
    let course: Course?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var name = ""
    @State private var teacher = ""
    @State private var classGroup = ""
    @State private var location = ""
    @State private var weekday = 1
    @State private var periodStart = 1
    @State private var periodEnd = 2
    @State private var startMinutes = 8 * 60
    @State private var endMinutes = 9 * 60 + 40
    @State private var weekStart = 1
    @State private var weekEnd = 16
    @State private var pattern: WeekPattern = .all
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("课程") {
                    LabeledContent("课程名") {
                        TextField("如 高等数学", text: $name)
                    }
                    LabeledContent("教师") {
                        TextField("如 张三", text: $teacher)
                    }
                    if semester.role == .teacher {
                        LabeledContent("班级") {
                            TextField("如 2023 级自动化 1 班", text: $classGroup)
                        }
                    }
                    LabeledContent("地点") {
                        TextField("如 A101", text: $location)
                    }
                    Text("一条课程记录对应一个时段；同一门课的其它时段在列表里单独编辑。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("时间") {
                    Picker("星期", selection: $weekday) {
                        ForEach(1...7, id: \.self) { day in
                            Text(Self.weekdayName(day)).tag(day)
                        }
                    }
                    Stepper("第 \(periodStart)–\(periodEnd) 节", value: $periodStart, in: 1...15)
                    Stepper("结束节次：\(periodEnd)", value: $periodEnd, in: 1...15)
                    DatePicker("开始", selection: binding(for: $startMinutes), displayedComponents: .hourAndMinute)
                    DatePicker("结束", selection: binding(for: $endMinutes), displayedComponents: .hourAndMinute)
                }

                Section {
                    Stepper("起始：第 \(weekStart) 周", value: $weekStart, in: 1...30)
                    Stepper("结束：第 \(weekEnd) 周", value: $weekEnd, in: 1...30)
                    Picker("规律", selection: $pattern) {
                        ForEach(WeekPattern.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                } header: {
                    Text("周次")
                } footer: {
                    Text("每周 = 每周都上；单周 = 奇数周（1、3、5…）；双周 = 偶数周（2、4、6…）。导入里写的「单双周」按每周处理。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(course == nil ? "新建课程" : "编辑课程")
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
        .frame(width: 480, height: 620)
        #endif
    }

    private func load() {
        guard !loaded else { return }
        loaded = true

        weekStart = 1
        weekEnd = semester.totalWeeks
        guard let course else { return }

        name = course.name
        teacher = course.teacher
        classGroup = course.classGroup
        location = course.location
        weekday = course.weekday
        periodStart = course.periodStart
        periodEnd = course.periodEnd
        startMinutes = course.startMinutes
        endMinutes = course.endMinutes
        weekStart = course.weekStart
        weekEnd = course.weekEnd
        pattern = course.weekPattern
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let target = course ?? Course(semesterID: semester.id, name: trimmed)
        if course == nil { context.insert(target) }

        target.semesterID = semester.id
        target.name = trimmed
        target.teacher = teacher
        target.classGroup = classGroup
        target.location = location
        target.weekday = min(7, max(1, weekday))
        target.periodStart = min(periodStart, periodEnd)
        target.periodEnd = max(periodStart, periodEnd)
        target.startMinutes = startMinutes
        target.endMinutes = max(startMinutes + 5, endMinutes)
        target.weekStart = min(weekStart, weekEnd)
        target.weekEnd = max(weekStart, weekEnd)
        target.weekPattern = pattern
        target.updatedAt = Date()
        target.isDeleted = false

        try? context.save()
        dismiss()
    }

    private static func weekdayName(_ day: Int) -> String {
        let names = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        return names[max(0, min(6, day - 1))]
    }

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
}
