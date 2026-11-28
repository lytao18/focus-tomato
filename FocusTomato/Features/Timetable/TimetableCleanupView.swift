import SwiftUI
import SwiftData
import FocusCore

/// 清理旧课表：可勾选部分时段、按整门课、按星期、或整学期全删。
/// 删除时同步清掉「课表」日历里由本 App 生成的逐周事件。
struct TimetableCleanupView: View {

    let semester: Semester

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allCourses: [Course]

    @State private var selected: Set<UUID> = []
    @State private var pendingIDs: Set<UUID> = []
    @State private var showConfirm = false
    @State private var confirmMessage = ""
    @State private var statusText: String?

    private var courses: [Course] {
        allCourses
            .filter { $0.semesterID == semester.id && !$0.isDeleted }
            .sorted {
                if $0.weekday != $1.weekday { return $0.weekday < $1.weekday }
                if $0.periodStart != $1.periodStart { return $0.periodStart < $1.periodStart }
                return $0.name < $1.name
            }
    }

    /// 含以前软删除课程：彻底清理时一起算上，避免旧事件残留
    private var semesterCoursesIncludingDeleted: [Course] {
        allCourses.filter { $0.semesterID == semester.id }
    }

    private var courseGroups: [(name: String, count: Int)] {
        Dictionary(grouping: courses, by: { $0.name.trimmingCharacters(in: .whitespaces) })
            .map { (name: $0.key, count: $0.value.count) }
            .filter { !$0.name.isEmpty }
            .sorted { $0.name < $1.name }
    }

    private var weekdayGroups: [(day: Int, count: Int)] {
        Dictionary(grouping: courses, by: { $0.weekday })
            .map { (day: $0.key, count: $0.value.count) }
            .sorted { $0.day < $1.day }
    }

    private var dateRange: (start: Date, end: Date) {
        let start = semester.firstWeekMonday.addingTimeInterval(-7 * 24 * 3600)
        let end = semester.firstWeekMonday.addingTimeInterval(Double(semester.totalWeeks + 1) * 7 * 24 * 3600)
        return (start, end)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if courses.isEmpty {
                        Text("本学期没有课程，已经清空。")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(courses) { course in
                        row(course)
                    }
                } header: {
                    Text("按时段删除（可多选）")
                } footer: {
                    Text("一条记录 = 一门课每周的这个时段。删除会清掉整学期的这门课，以及「课表」日历里对应的逐周事件。")
                }

                if !courseGroups.isEmpty {
                    Section("按课程整门删除") {
                        ForEach(courseGroups, id: \.name) { group in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(group.name)
                                    Text("\(group.count) 个时段")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("整门删除", role: .destructive) {
                                    requestDelete(
                                        ids: ids(ofCourseNamed: group.name),
                                        message: "将删除「\(group.name)」在整学期的 \(group.count) 个时段。"
                                    )
                                }
                                .font(.caption)
                            }
                        }
                    }
                }

                if !weekdayGroups.isEmpty {
                    Section("按星期整天删除") {
                        ForEach(weekdayGroups, id: \.day) { group in
                            HStack {
                                Text(Self.weekdayName(group.day))
                                Text("\(group.count) 条")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("删除这一天的排课", role: .destructive) {
                                    requestDelete(
                                        ids: Set(courses.filter { $0.weekday == group.day }.map(\.id)),
                                        message: "将删除\(Self.weekdayName(group.day))的全部 \(group.count) 条排课。"
                                    )
                                }
                                .font(.caption)
                            }
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        requestDelete(
                            ids: Set(semesterCoursesIncludingDeleted.map(\.id)),
                            message: "将删除本学期全部 \(semesterCoursesIncludingDeleted.count) 条排课记录，并同步清掉「课表」日历里的逐周事件。"
                        )
                    } label: {
                        Label("删除本学期全部课表", systemImage: "trash.fill")
                            .foregroundStyle(.red)
                    }
                    .disabled(courses.isEmpty)
                } footer: {
                    if let statusText {
                        Text(statusText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("删除只影响「课表」日历里带 focustomato 标记的事件，不会动你其它日历。")
                    }
                }
            }
            .navigationTitle("清理旧课表")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("删除选中（\(selected.count)）", role: .destructive) {
                        requestDelete(
                            ids: selected,
                            message: "将删除选中的 \(selected.count) 个时段。"
                        )
                    }
                    .disabled(selected.isEmpty)
                }
            }
            .alert("确认删除？", isPresented: $showConfirm) {
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) { performDeletion(pendingIDs) }
            } message: {
                Text(confirmMessage)
            }
        }
        #if os(macOS)
        .frame(minWidth: 640, minHeight: 520)
        #endif
    }

    private func row(_ course: Course) -> some View {
        Button {
            if selected.contains(course.id) {
                selected.remove(course.id)
            } else {
                selected.insert(course.id)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected.contains(course.id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected.contains(course.id) ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Self.weekdayName(course.weekday)) · 第 \(course.periodStart)–\(course.periodEnd) 节 · \(course.name)")
                        .font(.callout)
                    HStack(spacing: 8) {
                        if !course.location.isEmpty {
                            Text("📍 \(course.location)")
                        }
                        if !course.teacher.isEmpty {
                            Text("👤 \(course.teacher)")
                        }
                        Text("\(course.weekStart)–\(course.weekEnd) 周")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func ids(ofCourseNamed name: String) -> Set<UUID> {
        Set(semesterCoursesIncludingDeleted
            .filter { $0.name.trimmingCharacters(in: .whitespaces) == name }
            .map(\.id))
    }

    private func requestDelete(ids: Set<UUID>, message: String) {
        guard !ids.isEmpty else { return }
        pendingIDs = ids
        confirmMessage = message
        showConfirm = true
    }

    private func performDeletion(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        let targets = semesterCoursesIncludingDeleted.filter { ids.contains($0.id) }
        guard !targets.isEmpty else { return }

        for course in targets {
            context.delete(course)
        }
        try? context.save()

        let range = dateRange
        let removedEvents = CalendarService.shared.deleteCourseEvents(
            courseIDs: ids,
            from: range.start,
            to: range.end
        )

        selected.subtract(ids)
        if removedEvents > 0 {
            statusText = "已删除 \(targets.count) 条排课，同时清掉「课表」日历 \(removedEvents) 个事件。"
        } else {
            statusText = "已删除 \(targets.count) 条排课（日历里没有对应事件，或未授权/未写入过）。"
        }
    }

    static func weekdayName(_ weekday: Int) -> String {
        switch weekday {
        case 1: return "周一"
        case 2: return "周二"
        case 3: return "周三"
        case 4: return "周四"
        case 5: return "周五"
        case 6: return "周六"
        default: return "周日"
        }
    }
}
