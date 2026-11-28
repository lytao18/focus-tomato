import SwiftUI
import SwiftData
import FocusCore

struct TimetableTabView: View {

    @Environment(\.modelContext) private var context
    @Environment(\.openWindow) private var openWindow
    @Query private var semesters: [Semester]
    @Query private var courses: [Course]
    @Query private var slots: [PeriodSlot]

    @State private var showImport = false
    @State private var showSemesterSettings = false
    @State private var showNewCourse = false
    @State private var showCleanup = false
    @State private var showAllWeeks = false
    @State private var editingCourse: Course?
    @State private var isWriting = false
    @State private var statusText: String?
    @State private var statusIsError = false

    private var activeSemester: Semester? {
        semesters.first { $0.isActive } ?? semesters.first
    }

    /// 当前教学周；学期未开始或已结束为 nil
    private var currentWeek: Int? {
        guard let semester = activeSemester else { return nil }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: semester.firstWeekMonday)
        let today = calendar.startOfDay(for: .now)
        guard let days = calendar.dateComponents([.day], from: start, to: today).day, days >= 0 else { return nil }
        let week = days / 7 + 1
        return week <= semester.totalWeeks ? week : nil
    }

    private var visibleCourses: [Course] {
        guard !showAllWeeks, let week = currentWeek else { return semesterCourses }
        return semesterCourses.filter { $0.isActive(in: week) }
    }

    private var semesterCourses: [Course] {
        guard let activeSemester else { return [] }
        return courses
            .filter { $0.semesterID == activeSemester.id && !$0.isDeleted }
            .sorted {
                if $0.weekday != $1.weekday { return $0.weekday < $1.weekday }
                return $0.startMinutes < $1.startMinutes
            }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let semester = activeSemester {
                        semesterCard(semester)
                        actionsCard(semester)
                        courseList
                    } else {
                        emptyState
                    }
                }
                .padding(20)
            }
            .navigationTitle("课表")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        showSemesterSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    Button {
                        #if os(macOS)
                        openWindow(id: "timetable-import")
                        #else
                        showImport = true
                        #endif
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                }
            }
            .modifier(ImportSheetModifier(isPresented: $showImport))
            .sheet(isPresented: $showSemesterSettings) {
                SemesterSettingsView(semester: activeSemester)
            }
            .sheet(isPresented: $showNewCourse) {
                if let semester = activeSemester {
                    CourseEditorView(semester: semester, course: nil)
                }
            }
            .sheet(isPresented: $showCleanup) {
                if let semester = activeSemester {
                    TimetableCleanupView(semester: semester)
                }
            }
            .sheet(item: $editingCourse) { course in
                if let semester = activeSemester {
                    CourseEditorView(semester: semester, course: course)
                }
            }
        }
    }

    // MARK: - 学期卡片

    private func semesterCard(_ semester: Semester) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(semester.name)
                    .font(.title3.weight(.semibold))
                Spacer()
                Text(weekBadge(semester))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Label("第 1 周 \(semester.firstWeekMonday.formatted(.dateTime.month().day()))", systemImage: "calendar")
                Label("\(semester.totalWeeks) 周", systemImage: "number")
                Label("\(slots.filter { $0.semesterID == semester.id }.count) 节", systemImage: "clock")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Text("课表身份")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("课表身份", selection: Binding(
                    get: { semester.role },
                    set: { semester.role = $0; try? context.save() }
                )) {
                    ForEach(TimetableRole.allCases) { role in
                        Text(role.displayName).tag(role)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)
                .controlSize(.small)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private func weekBadge(_ semester: Semester) -> String {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: semester.firstWeekMonday)
        let today = calendar.startOfDay(for: .now)
        guard let days = calendar.dateComponents([.day], from: start, to: today).day else { return "" }
        if days < 0 { return "未开始" }
        let week = days / 7 + 1
        if week > semester.totalWeeks { return "已结束" }
        return "第 \(week) 周"
    }

    // MARK: - 操作

    private func actionsCard(_ semester: Semester) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    #if os(macOS)
                    ImportWindowController.shared.show {
                        TimetableImportView().modelContainer(context.container)
                    }
                    #else
                    showImport = true
                    #endif
                } label: {
                    Label("导入课表截图", systemImage: "text.viewfinder")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    showNewCourse = true
                } label: {
                    Label("手动添加", systemImage: "plus")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    writeToCalendar(semester)
                } label: {
                    if isWriting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("写入「课表」日历", systemImage: "calendar.badge.plus")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isWriting || semesterCourses.isEmpty)

                Button {
                    showCleanup = true
                } label: {
                    Label("清理旧课表", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .disabled(semesterCourses.isEmpty)
            }

            if let statusText {
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(statusIsError ? Color.red : Color.secondary)
            }

            Text("逐周生成单次事件（不用重复规则），同一门课同一天重复写入不会产生重复事件。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 课程列表

    private var courseList: some View {
        VStack(alignment: .leading, spacing: 14) {
            if semesterCourses.isEmpty {
                Text(activeSemester?.role == .teacher
                     ? "还没有授课安排。点「导入课表截图」或「手动添加」。"
                     : "还没有课程。点「导入课表截图」或「手动添加」。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                weekHeader
                if visibleCourses.isEmpty {
                    Text("这一周没有课（已按起止周和单双周过滤）。切到「全部」可以看到整学期安排。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    ForEach(1...7, id: \.self) { weekday in
                        let items = visibleCourses.filter { $0.weekday == weekday }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(weekdayName(weekday))
                                    .font(.headline)
                                ForEach(items) { course in
                                    courseRow(course)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var weekHeader: some View {
        HStack(spacing: 10) {
            if let week = currentWeek, let semester = activeSemester {
                let monday = Calendar.current.date(byAdding: .day, value: (week - 1) * 7, to: semester.firstWeekMonday) ?? semester.firstWeekMonday
                Text("第 \(week) 周 · \(weekRangeText(from: monday))")
                    .font(.subheadline.weight(.medium))
            } else {
                Text("学期未开始或已结束，显示全部课程")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("查看范围", selection: $showAllWeeks) {
                Text("本周").tag(false)
                Text("全部").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 110)
            .controlSize(.small)
        }
    }

    private func weekRangeText(from monday: Date) -> String {
        let calendar = Calendar.current
        let sunday = calendar.date(byAdding: .day, value: 6, to: monday) ?? monday
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M/d"
        return "\(formatter.string(from: monday))–\(formatter.string(from: sunday))"
    }

    private func courseRow(_ course: Course) -> some View {
        Button {
            editingCourse = course
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(course.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    HStack(spacing: 8) {
                        Text(course.timeText)
                        Text("第 \(course.periodStart)–\(course.periodEnd) 节")
                        if !course.location.isEmpty {
                            Text(course.location)
                        }
                        if activeSemester?.role == .teacher, !course.classGroup.isEmpty {
                            Text("👥 \(course.classGroup)")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(course.weekText)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    if let week = currentWeek, course.isActive(in: week) {
                        Text("本周")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                    }
                }
            }
            .padding(12)
            .background(Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("删除", role: .destructive) {
                deleteCourses([course])
            }
        }
    }

    private func deleteCourses(_ targets: [Course]) {
        guard let semester = activeSemester, !targets.isEmpty else { return }
        let ids = Set(targets.map(\.id))
        for course in targets {
            context.delete(course)
        }
        try? context.save()

        let start = semester.firstWeekMonday.addingTimeInterval(-7 * 24 * 3600)
        let end = semester.firstWeekMonday.addingTimeInterval(Double(semester.totalWeeks + 1) * 7 * 24 * 3600)
        let removed = CalendarService.shared.deleteCourseEvents(courseIDs: ids, from: start, to: end)
        statusText = removed > 0 ? "已删除课程，并清掉「课表」日历 \(removed) 个事件。" : "已删除课程。"
        statusIsError = false
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("还没有学期")
                .font(.title3.weight(.medium))
            Text("先建一个学期（第 1 周周几、总共几周），再导入课表截图。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button("新建学期") { showSemesterSettings = true }
                    .buttonStyle(.borderedProminent)
                Button("导入课表") {
                    #if os(macOS)
                    ImportWindowController.shared.show {
                        TimetableImportView().modelContainer(context.container)
                    }
                    #else
                    showImport = true
                    #endif
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    // MARK: - 写入日历

    private func writeToCalendar(_ semester: Semester) {
        statusText = nil
        statusIsError = false

        let service = CalendarService.shared
        service.refresh()
        guard service.isAuthorized else {
            statusText = "还没有日历权限。请到「日历」页点「允许访问日历」。"
            statusIsError = true
            return
        }

        let occurrences = CourseExpander.occurrences(courses: semesterCourses, semester: semester)
        guard !occurrences.isEmpty else {
            statusText = "没有可写入的课程。"
            statusIsError = true
            return
        }

        isWriting = true
        var written = 0
        var failed = 0
        for occurrence in occurrences {
            let id = service.exportCourseOccurrence(
                courseID: occurrence.courseID,
                title: occurrence.title,
                location: occurrence.location,
                teacher: occurrence.teacher,
                start: occurrence.start,
                end: occurrence.end
            )
            if id != nil { written += 1 } else { failed += 1 }
        }
        isWriting = false

        if failed == 0 {
            statusText = "已同步 \(written) 条课表事件到「课表」日历。"
            statusIsError = false
        } else if written > 0 {
            statusText = "已同步 \(written) 条，另有 \(failed) 条失败：\(service.lastError ?? "未知原因")"
            statusIsError = true
        } else {
            statusText = "写入失败：\(service.lastError ?? "未知原因")"
            statusIsError = true
        }
    }

    private func weekdayName(_ day: Int) -> String {
        let names = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        return names[max(0, min(6, day - 1))]
    }
}


/// macOS 不再用 sheet 承载导入页：sheet 挂上后主窗口关不掉、叠加文件面板会假死。
private struct ImportSheetModifier: ViewModifier {
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        #if os(iOS)
        content.sheet(isPresented: $isPresented) { TimetableImportView() }
        #else
        content
        #endif
    }
}
