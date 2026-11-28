import SwiftUI
import EventKit

#if os(iOS)
import UIKit
#endif

struct CalendarView: View {

    private let service = CalendarService.shared

    @AppStorage("calendarWriteEnabled") private var writeEnabled = false
    @State private var selectedIDs: Set<String> = []
    @State private var events: [CalendarEventSummary] = []
    @State private var range: CalendarRange = .today
    @Environment(\.openURL) private var openURL

    enum CalendarRange: String, CaseIterable, Identifiable {
        case today = "今天"
        case week = "未来 7 天"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    authorizationSection
                    if service.isAuthorized {
                        writeSection
                        readCalendarSection
                        agendaSection
                    }
                }
                .padding(20)
            }
            .navigationTitle("日历")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        refreshAll()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .onAppear(perform: refreshAll)
            .onChange(of: range) { _, _ in reloadEvents() }
        }
    }

    // MARK: - 权限

    private var authorizationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch service.authorization {
            case .fullAccess:
                Label("已获得日历权限", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                Text("已读取 \(service.calendars.count) 个日历。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

            case .notDetermined:
                Text("需要日历权限才能读取你的日程、把专注记录写进日历。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    Task {
                        await service.requestAccess()
                        syncSelection()
                        reloadEvents()
                    }
                } label: {
                    Label("允许访问日历", systemImage: "calendar.badge.plus")
                }
                .buttonStyle(.borderedProminent)

            default:
                Text("日历权限被拒绝。请到「系统设置 → 隐私与安全性 → 日历」里打开本应用的开关。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("打开系统设置") {
                    openSystemSettings()
                }
                .buttonStyle(.bordered)
            }

            if let error = service.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private func openSystemSettings() {
        #if os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            openURL(url)
        }
        #else
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
        #endif
    }

    // MARK: - 写入

    private var writeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $writeEnabled) {
                Text("把专注记录写入「专注」日历")
                    .font(.headline)
            }
            Text("每次工作专注（未中断、满 1 分钟）结束后，会在「专注」日历里生成一条事件；重复触发不会产生重复事件。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 读取日历

    private var readCalendarSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("读取哪些日历")
                    .font(.headline)
                Spacer()
                Button(selectedIDs.count == service.calendars.count ? "全不选" : "全选") {
                    if selectedIDs.count == service.calendars.count {
                        selectedIDs = []
                    } else {
                        selectedIDs = Set(service.calendars.map(\.calendarIdentifier))
                    }
                    service.selectedReadCalendarIDs = Array(selectedIDs)
                    reloadEvents()
                }
                .font(.footnote)
            }

            if service.calendars.isEmpty {
                Text("没有找到日历。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(service.calendars, id: \.calendarIdentifier) { calendar in
                        Toggle(isOn: Binding(
                            get: { selectedIDs.contains(calendar.calendarIdentifier) },
                            set: { isOn in
                                if isOn {
                                    selectedIDs.insert(calendar.calendarIdentifier)
                                } else {
                                    selectedIDs.remove(calendar.calendarIdentifier)
                                }
                                service.selectedReadCalendarIDs = Array(selectedIDs)
                                reloadEvents()
                            }
                        )) {
                            Text(calendar.title)
                                .lineLimit(1)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 日程

    private var agendaSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("我的日程")
                    .font(.headline)
                Spacer()
                Picker("", selection: $range) {
                    ForEach(CalendarRange.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 200)
            }

            if events.isEmpty {
                Text("这段时间没有日程。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 8) {
                    ForEach(events) { event in
                        HStack(spacing: 12) {
                            VStack(spacing: 2) {
                                Text(event.start.formatted(date: .omitted, time: .shortened))
                                    .font(.footnote.weight(.medium))
                                    .monospacedDigit()
                                Text(event.end.formatted(date: .omitted, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .frame(width: 58, alignment: .leading)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.title)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    if range == .week {
                                        Text(event.start.formatted(.dateTime.month().day()))
                                    }
                                    Text(event.calendarTitle)
                                        .foregroundStyle(.tertiary)
                                }
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 6)
                        if event.id != events.last?.id { Divider() }
                    }
                }
            }
        }
        .padding(14)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 刷新

    private func refreshAll() {
        service.refresh()
        syncSelection()
        service.ensureDefaultSelection()
        syncSelection()
        reloadEvents()
    }

    private func syncSelection() {
        selectedIDs = Set(service.selectedReadCalendarIDs)
    }

    private func reloadEvents() {
        let calendar = Calendar.current
        let start = range == .today
            ? calendar.startOfDay(for: .now)
            : calendar.startOfDay(for: .now)
        let end: Date
        switch range {
        case .today:
            end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        case .week:
            end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        }
        events = service.events(from: start, to: end)
    }
}
