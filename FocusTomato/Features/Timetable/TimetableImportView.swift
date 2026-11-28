import SwiftUI
import UniformTypeIdentifiers
import os

#if os(macOS)
import AppKit
#endif
import SwiftData
import PhotosUI
import FocusCore

/// 课表导入：选图 → OCR 识别 → 人工校正 → 保存课程
struct TimetableImportView: View {

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @Query private var semesters: [Semester]
    @Query private var courses: [Course]
    @Query private var allSlots: [PeriodSlot]

    @State private var photoItem: PhotosPickerItem?
    @State private var showFileImporter = false
    #if os(macOS)
    @State private var openPanel: NSOpenPanel?
    #endif
    @State private var watchdog: Task<Void, Never>?
    private static let logger = Logger(subsystem: "com.ev.focustomato", category: "import")
    @State private var step: Step = .pick
    @State private var errorText: String?
    @State private var drafts: [ParsedCourseDraft] = []
    @State private var periods: [ParsedPeriod] = []
    @State private var detectedWeekdayColumns = 0

    @State private var semesterName = ""
    @State private var firstWeekMonday = Date()
    @State private var totalWeeks = 16
    @State private var replacePeriods = true
    @State private var syncSameCourse = true
    @State private var replaceExistingCourses = false
    @State private var loadedDefaults = false

    enum Step: Equatable {
        case pick
        case processing
        case review
    }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .pick:
                    pickView
                case .processing:
                    VStack(spacing: 14) {
                        ProgressView()
                            .controlSize(.large)
                        Text("正在识别课表…")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .review:
                    reviewView
                }
            }
            .navigationTitle("导入课表")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { closeImport() }
                        .keyboardShortcut(.cancelAction)
                }
                if step == .review {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("导入") { save() }
                            .disabled(drafts.allSatisfy { $0.name.trimmingCharacters(in: .whitespaces).isEmpty })
                    }
                }
            }
            .onChange(of: photoItem) { _, newValue in
                guard let newValue else { return }
                Task { await loadAndRecognize(newValue) }
            }
            .onAppear(perform: loadDefaults)
        }
        .frame(minWidth: 700, minHeight: 480)
        .onDisappear {
            watchdog?.cancel()
            #if os(macOS)
            if let panel = openPanel { panel.cancel(nil) }
            openPanel = nil
            #endif
        }
    }

    // MARK: - 选图

    private var pickView: some View {
        VStack(spacing: 16) {
            Image(systemName: "text.viewfinder")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("选一张课表截图")
                .font(.title3.weight(.medium))
            Text("支持相册图片、截图，也能直接读 Excel（.xlsx）和 CSV 课表。识别后可以逐条校正，再写进「课表」日历。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            PhotosPicker(selection: $photoItem, matching: .images) {
                Label("选择课表图片", systemImage: "photo")
                    .frame(minWidth: 160)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            filePickButton

            if let errorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            Button("关闭导入窗口") { closeImport() }
                .buttonStyle(.borderless)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    @ViewBuilder
    private var filePickButton: some View {
        let button = Button {
            chooseFile()
        } label: {
            Label("导入 Excel / CSV / 图片文件", systemImage: "folder")
                .frame(minWidth: 220)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)

        #if os(iOS)
        button.fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: Self.fileTypes,
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            Task { await importFile(url: url) }
        }
        #else
        button
        #endif
    }

    private var isMacOS: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    private func chooseFile() {
        #if os(macOS)
        // 同一时间只允许一个面板：已开着就把它提到前面
        if let existing = openPanel {
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.fileTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = "选一张课表截图，或 .xlsx / .csv 课表文件"
        panel.prompt = "导入"
        openPanel = panel

        // 关键：不再用 beginSheetModal（sheet 挂上后窗口关不掉、取消也失效）。
        // begin 会把面板作为独立浮动窗口显示，不阻塞主窗口，也不阻止关闭。
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            Self.logger.info("panel response=\(response.rawValue, privacy: .public)")
            self.openPanel = nil
            guard response == .OK, let url = panel.url else { return }
            Self.logger.info("panel picked \(url.lastPathComponent, privacy: .public)")
            Task { await self.importFile(url: url) }
        }
        #else
        showFileImporter = true
        #endif
    }

    private static var fileTypes: [UTType] {
        var types: [UTType] = [.image, .commaSeparatedText, .tabSeparatedText, .plainText]
        for ext in ["xlsx", "xlsm", "xls"] {
            if let type = UTType(filenameExtension: ext) {
                types.append(type)
            }
        }
        return types
    }

    private func importFile(url: URL) async {
        Self.logger.info("import begin ext=\(url.pathExtension.lowercased(), privacy: .public)")
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: url)
            }.value
            Self.logger.info("file bytes=\(data.count, privacy: .public)")
            switch url.pathExtension.lowercased() {
            case "xlsx", "xlsm":
                await recognizeSpreadsheet(data: data)
            case "xls":
                await MainActor.run {
                    errorText = "旧版 .xls 读不了，请在 Excel 里另存为 .xlsx 或 CSV 再导入。"
                    step = .pick
                }
            case "csv", "tsv", "txt":
                await recognizeCSV(data: data)
            default:
                await recognize(data: data)
            }
        } catch {
            await MainActor.run {
                errorText = error.localizedDescription
                step = .pick
            }
        }
    }

    private func loadAndRecognize(_ item: PhotosPickerItem) async {
        errorText = nil
        step = .processing
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw TimetableOCRService.OCRError.invalidImage
            }
            await recognize(data: data)
        } catch {
            await MainActor.run {
                errorText = error.localizedDescription
                step = .pick
            }
        }
    }

    private func recognize(data: Data) async {
        errorText = nil
        step = .processing
        startWatchdog()
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                let blocks = try TimetableOCRService.recognizeText(data: data)
                return TimetableParser.parse(blocks: blocks)
            }.value
            await apply(
                result,
                emptyHint: "没识别出课程。可以换一张更清晰、正对课表的截图，或先手动添加课程。"
            )
        } catch {
            await MainActor.run {
                errorText = error.localizedDescription
                step = .pick
            }
        }
    }

    private func recognizeSpreadsheet(data: Data) async {
        errorText = nil
        step = .processing
        startWatchdog()
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                let grid = try XLSXReader.grid(from: data)
                Self.logger.info("grid rows=\(grid.rows.count) cols=\(grid.rows.first?.count ?? 0, privacy: .public) merges=\(grid.merges.count, privacy: .public)")
                return SpreadsheetTimetableParser.parse(grid: grid)
            }.value
            await apply(
                result,
                emptyHint: "表格里没找到「周一…周日」表头。请确认第一行是星期，或先手动添加课程。"
            )
        } catch {
            await MainActor.run {
                errorText = error.localizedDescription
                step = .pick
            }
        }
    }

    private func recognizeCSV(data: Data) async {
        errorText = nil
        step = .processing
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            errorText = "CSV 解码失败，换个 UTF-8 编码的文件试试。"
            step = .pick
            return
        }
        let grid = CSVGridReader.grid(from: text)
        let result = SpreadsheetTimetableParser.parse(grid: grid)
        await apply(
            result,
            emptyHint: "CSV 里没找到「周一…周日」表头。请确认第一行是星期，或先手动添加课程。"
        )
    }

    private func startWatchdog() {
        watchdog?.cancel()
        watchdog = Task { @MainActor in
            try? await Task.sleep(for: .seconds(25))
            guard !Task.isCancelled else { return }
            guard step == .processing else { return }
            errorText = "解析超过 25 秒，已中止。文件可能太大或格式特殊，换 CSV 再试一次。"
            step = .pick
        }
    }

    @MainActor
    private func apply(_ result: TimetableParseResult, emptyHint: String) {
        watchdog?.cancel()
        Self.logger.info("import parsed courses=\(result.courses.count, privacy: .public) periods=\(result.periods.count, privacy: .public)")
        drafts = result.courses
        periods = result.periods
        if result.periods.contains(where: { $0.source == .ocr }) {
            replacePeriods = true
        }
        detectedWeekdayColumns = result.weekdayColumnCount
        harmonizeSharedFields()
        if drafts.isEmpty {
            errorText = emptyHint
        }
        step = .review
    }

    private func closeImport() {
        watchdog?.cancel()
        watchdog = nil
        #if os(macOS)
        Self.logger.info("close import requested step=\(String(describing: step), privacy: .public)")
        if let panel = openPanel {
            panel.cancel(nil)
            openPanel = nil
        }
        ImportWindowController.shared.close()
        // 如果将来又用 sheet 呈现，dismiss 才是有效的关闭方式；Window 场景里它无害
        dismiss()
        #else
        dismiss()
        #endif
    }

    // MARK: - 校正

    private var reviewView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                summaryCard
                semesterCard
                periodCard
                courseListCard
            }
            .padding(20)
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("识别结果")
                .font(.headline)
            Text("\(drafts.count) 门课程 · \(detectedWeekdayColumns) 个星期列 · \(periods.count) 节作息")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let errorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private var semesterCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("学期")
                .font(.headline)
            TextField("学期名称", text: $semesterName)
            DatePicker("第 1 周周一", selection: $firstWeekMonday, displayedComponents: .date)
            Stepper("总周数：\(totalWeeks) 周", value: $totalWeeks, in: 1...30)
            Toggle("覆盖本学期已有课程", isOn: $replaceExistingCourses)
        }
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private var periodCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("作息时间")
                    .font(.headline)
                Spacer()
                if periods.contains(where: { $0.source == .ocr }) {
                    Toggle("用图里的时间", isOn: $replacePeriods)
                        .font(.footnote)
                }
            }

            if periods.isEmpty {
                Text("没有识别到时间，将使用学期已有的作息。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 4) {
                    ForEach(periods, id: \.index) { period in
                        HStack(spacing: 6) {
                            Text("第 \(period.index) 节")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(Course.minutesText(period.startMinutes))-\(Course.minutesText(period.endMinutes))")
                                .font(.caption.monospacedDigit())
                        }
                    }
                }
                if replacePeriods, periods.contains(where: { $0.source == .ocr }) {
                    Text("导入后会用这些时间覆盖本学期的作息表。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private var courseListCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("课程（可逐条修改）")
                    .font(.headline)
                Spacer()
                Toggle("同名课程共用地点/教师", isOn: $syncSameCourse)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.caption)
                    .help("打开时，改一处地点或教师会同步到同一门课的所有时段")
                Button(action: addDraft) {
                    Label("添加", systemImage: "plus")
                }
                .font(.footnote)
            }

            ForEach($drafts) { $draft in
                draftRow($draft)
            }

            if drafts.isEmpty {
                Text("还没有课程。可以点右上角「添加」手动录入。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private func draftRow(_ draft: Binding<ParsedCourseDraft>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("课程名", text: draft.name)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.weight(.medium))
                Button {
                    let id = draft.wrappedValue.id
                    drafts.removeAll { $0.id == id }
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .help("删除这条课程")
            }

            HStack(spacing: 10) {
                Picker(selection: draft.weekday) {
                    ForEach(1...7, id: \.self) { day in
                        Text(Self.weekdayName(day)).tag(day)
                    }
                } label: {
                    Text("星期")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 130)

                Spacer(minLength: 6)

                Text("第 \(draft.wrappedValue.periodStart)–\(draft.wrappedValue.periodEnd) 节")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Stepper("", value: draft.periodStart, in: 1...15)
                    .labelsHidden()
                    .help("起始节次")
                Stepper("", value: draft.periodEnd, in: 1...15)
                    .labelsHidden()
                    .help("结束节次")
            }

            HStack(spacing: 8) {
                Label("周次", systemImage: "calendar.badge.clock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 58, alignment: .leading)
                Stepper("第 \(draft.wrappedValue.weekStart ?? 1) 周", value: weekStartBinding(draft), in: 1...30)
                    .font(.caption)
                Text("–")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Stepper("第 \(draft.wrappedValue.weekEnd ?? totalWeeks) 周", value: weekEndBinding(draft), in: 1...30)
                    .font(.caption)
                Picker("规律", selection: draft.weekPattern) {
                    ForEach(WeekPattern.allCases) { pattern in
                        Text(pattern.displayName).tag(pattern)
                    }
                }
                .labelsHidden()
                .frame(width: 76)
                .controlSize(.small)
                .help("每周=每周都上；单周=奇数周；双周=偶数周")
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Label("地点", systemImage: "mappin.and.ellipse")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 58, alignment: .leading)
                TextField("如 A101 / 机房302", text: draft.location)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .onChange(of: draft.wrappedValue.location) { _, _ in
                        syncSharedField(from: draft.wrappedValue.id, isLocation: true)
                    }
            }

            HStack(spacing: 8) {
                Label("教师", systemImage: "person")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 58, alignment: .leading)
                TextField("如 张三", text: draft.teacher)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .onChange(of: draft.wrappedValue.teacher) { _, _ in
                        syncSharedField(from: draft.wrappedValue.id, isLocation: false)
                    }
                Button {
                    refillFromRaw(draft.wrappedValue.id)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("按识别到的原文，重新拆一次名称/地点/教师")
            }

            if !draft.wrappedValue.rawText.isEmpty {
                Text("原文：" + draft.wrappedValue.rawText.replacingOccurrences(of: "\n", with: " / "))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
        }
        .padding(12)
        .background(Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private func weekStartBinding(_ draft: Binding<ParsedCourseDraft>) -> Binding<Int> {
        Binding(
            get: { draft.wrappedValue.weekStart ?? 1 },
            set: { draft.wrappedValue.weekStart = $0 }
        )
    }

    private func weekEndBinding(_ draft: Binding<ParsedCourseDraft>) -> Binding<Int> {
        Binding(
            get: { draft.wrappedValue.weekEnd ?? totalWeeks },
            set: { draft.wrappedValue.weekEnd = $0 }
        )
    }

    /// 同一门课（同课程名）只保留一份地点、教师；改一处就同步到它的所有时段
    private func syncSharedField(from id: UUID, isLocation: Bool) {
        guard syncSameCourse else { return }
        guard let source = drafts.first(where: { $0.id == id }) else { return }
        let name = source.name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        for index in drafts.indices where drafts[index].id != id {
            guard drafts[index].name.trimmingCharacters(in: .whitespaces) == name else { continue }
            if isLocation {
                if drafts[index].location != source.location {
                    drafts[index].location = source.location
                }
            } else if drafts[index].teacher != source.teacher {
                drafts[index].teacher = source.teacher
            }
        }
    }

    private func refillFromRaw(_ id: UUID) {
        guard let index = drafts.firstIndex(where: { $0.id == id }) else { return }
        let text = drafts[index].rawText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let parts = TimetableParser.splitCell(text)
        if !parts.name.isEmpty { drafts[index].name = parts.name }
        drafts[index].location = parts.location
        drafts[index].teacher = parts.teacher
    }

    private func harmonizeSharedFields() {
        for name in Set(drafts.map { $0.name.trimmingCharacters(in: .whitespaces) }) where !name.isEmpty {
            let items = drafts.filter { $0.name.trimmingCharacters(in: .whitespaces) == name }
            guard items.count > 1 else { continue }
            let location = items.first(where: { !$0.location.isEmpty })?.location ?? ""
            let teacher = items.first(where: { !$0.teacher.isEmpty })?.teacher ?? ""
            for index in drafts.indices where drafts[index].name.trimmingCharacters(in: .whitespaces) == name {
                if drafts[index].location.isEmpty { drafts[index].location = location }
                if drafts[index].teacher.isEmpty { drafts[index].teacher = teacher }
            }
        }
    }

    private func addDraft() {
        drafts.append(
            ParsedCourseDraft(
                name: "",
                weekday: 1,
                periodStart: 1,
                periodEnd: 2,
                startMinutes: periods.first?.startMinutes,
                endMinutes: periods.first?.endMinutes
            )
        )
    }

    // MARK: - 默认值

    private func loadDefaults() {
        guard !loadedDefaults else { return }
        loadedDefaults = true

        if let semester = semesters.first(where: { $0.isActive }) ?? semesters.first {
            semesterName = semester.name
            firstWeekMonday = semester.firstWeekMonday
            totalWeeks = semester.totalWeeks
        } else {
            semesterName = "2026 秋季"
            firstWeekMonday = SemesterSettingsView.upcomingMonday()
            totalWeeks = 16
        }

        let stored = allSlots
            .filter { $0.semesterID == (semesters.first(where: { $0.isActive }) ?? semesters.first)?.id }
            .sorted { $0.index < $1.index }
        if stored.isEmpty, periods.isEmpty {
            periods = TimetableParser.defaultPeriods()
            replacePeriods = false
        }
    }

    // MARK: - 保存

    private func save() {
        let targetSemester: Semester
        if let existing = semesters.first(where: { $0.isActive }) ?? semesters.first {
            targetSemester = existing
        } else {
            targetSemester = Semester()
            context.insert(targetSemester)
        }

        targetSemester.name = semesterName.trimmingCharacters(in: .whitespacesAndNewlines)
        targetSemester.firstWeekMonday = Calendar.current.startOfDay(for: firstWeekMonday)
        targetSemester.totalWeeks = totalWeeks
        targetSemester.isActive = true

        let hasExistingSlots = allSlots.contains { $0.semesterID == targetSemester.id }
        if !periods.isEmpty, replacePeriods || !hasExistingSlots {
            for slot in allSlots where slot.semesterID == targetSemester.id {
                context.delete(slot)
            }
            for period in periods {
                context.insert(
                    PeriodSlot(
                        semesterID: targetSemester.id,
                        index: period.index,
                        startMinutes: period.startMinutes,
                        endMinutes: period.endMinutes,
                        source: period.source
                    )
                )
            }
        }

        if replaceExistingCourses {
            for course in courses where course.semesterID == targetSemester.id {
                course.isDeleted = true
            }
        }

        // 没有作息记录时补一份，保证课程有时间
        let effectivePeriods: [ParsedPeriod] = {
            if periods.isEmpty {
                return TimetableParser.defaultPeriods()
            }
            return periods
        }()

        for draft in drafts {
            let trimmed = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let startPeriod = effectivePeriods.first { $0.index == draft.periodStart }
            let endPeriod = effectivePeriods.first { $0.index == draft.periodEnd }
            let startMinutes = draft.startMinutes ?? startPeriod?.startMinutes ?? 8 * 60
            let endMinutes = draft.endMinutes ?? endPeriod?.endMinutes ?? (startMinutes + 45)

            let startWeek = max(1, draft.weekStart ?? 1)
            let endWeek = min(totalWeeks, max(startWeek, draft.weekEnd ?? totalWeeks))

            let course = Course(
                semesterID: targetSemester.id,
                name: trimmed,
                teacher: draft.teacher,
                location: draft.location,
                weekday: draft.weekday,
                periodStart: min(draft.periodStart, draft.periodEnd),
                periodEnd: max(draft.periodStart, draft.periodEnd),
                startMinutes: startMinutes,
                endMinutes: max(startMinutes + 5, endMinutes),
                weekStart: startWeek,
                weekEnd: endWeek,
                weekPattern: draft.weekPattern
            )
            context.insert(course)
        }

        try? context.save()
        closeImport()
    }

    private static func weekdayName(_ day: Int) -> String {
        let names = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        return names[max(0, min(6, day - 1))]
    }
}
