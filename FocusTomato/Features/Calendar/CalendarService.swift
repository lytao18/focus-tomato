import Foundation
import EventKit
import Observation

/// 一条只读的日程摘要（从 EventKit 取来给界面展示）
struct CalendarEventSummary: Identifiable, Hashable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let calendarTitle: String
}

/// EventKit 封装：读取日程 + 把专注会话写入独立「专注」日历
@MainActor
@Observable
final class CalendarService {
    static let shared = CalendarService()

    private let store = EKEventStore()

    private(set) var authorization: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    private(set) var calendars: [EKCalendar] = []
    private(set) var lastError: String?

    private static let writeEnabledKey = "calendarWriteEnabled"
    private static let readIDsKey = "calendarReadIDs"
    private static let focusCalendarIDKey = "focusCalendarID"
    static let timetableCalendarIDKey = "timetableCalendarID"

    var isAuthorized: Bool {
        if #available(macOS 14.0, iOS 17.0, *) {
            return authorization == .fullAccess
        } else {
            return authorization == .authorized
        }
    }

    var writeEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.writeEnabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.writeEnabledKey) }
    }

    /// 读取哪些日历；空数组表示未配置过
    var selectedReadCalendarIDs: [String] {
        get { UserDefaults.standard.stringArray(forKey: Self.readIDsKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: Self.readIDsKey) }
    }

    // MARK: - 权限

    func refresh() {
        authorization = EKEventStore.authorizationStatus(for: .event)
        if isAuthorized {
            calendars = store.calendars(for: .event).sorted { $0.title < $1.title }
        } else {
            calendars = []
        }
    }

    func requestAccess() async {
        do {
            if #available(macOS 14.0, iOS 17.0, *) {
                try await store.requestFullAccessToEvents()
            } else {
                try await store.requestAccess(to: .event)
            }
            lastError = nil
        } catch {
            lastError = "授权失败：\(error.localizedDescription)"
        }
        refresh()
        if selectedReadCalendarIDs.isEmpty {
            selectedReadCalendarIDs = calendars.map(\.calendarIdentifier)
        }
    }

    /// 首次进入且已授权时，默认勾选全部日历
    func ensureDefaultSelection() {
        if selectedReadCalendarIDs.isEmpty, !calendars.isEmpty {
            selectedReadCalendarIDs = calendars.map(\.calendarIdentifier)
        }
    }

    // MARK: - 读取

    func events(from start: Date, to end: Date) -> [CalendarEventSummary] {
        guard isAuthorized, !calendars.isEmpty else { return [] }
        let selected = selectedReadCalendarIDs
        let scoped = calendars.filter { selected.isEmpty || selected.contains($0.calendarIdentifier) }
        guard !scoped.isEmpty else { return [] }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: scoped)
        return store.events(matching: predicate)
            .map { event in
                CalendarEventSummary(
                    id: event.eventIdentifier ?? UUID().uuidString,
                    title: event.title ?? "(无标题)",
                    start: event.startDate,
                    end: event.endDate,
                    isAllDay: event.isAllDay,
                    calendarTitle: event.calendar?.title ?? ""
                )
            }
            .sorted { $0.start < $1.start }
    }

    // MARK: - 写入

    /// 确保存在可写的「专注」日历
    func ensureFocusCalendar() -> EKCalendar? {
        ensureCalendar(title: "专注", key: Self.focusCalendarIDKey)
    }

    /// 确保存在指定标题的日历（不存在则创建，优先 iCloud 账户）
    func ensureCalendar(title: String, key: String) -> EKCalendar? {
        if let id = UserDefaults.standard.string(forKey: key),
           let existing = store.calendar(withIdentifier: id),
           existing.allowsContentModifications {
            return existing
        }

        if let existing = calendars.first(where: { $0.title == title && $0.allowsContentModifications }) {
            UserDefaults.standard.set(existing.calendarIdentifier, forKey: key)
            return existing
        }

        guard let source = preferredSource() else {
            lastError = "没有可用的日历账户，无法创建「\(title)」日历"
            return nil
        }

        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = title
        calendar.source = source
        do {
            try store.saveCalendar(calendar, commit: true)
            UserDefaults.standard.set(calendar.calendarIdentifier, forKey: key)
            refresh()
            return calendar
        } catch {
            lastError = "创建「\(title)」日历失败：\(error.localizedDescription)"
            return nil
        }
    }

    private func preferredSource() -> EKSource? {
        if let iCloud = store.sources.first(where: { $0.sourceType == .calDAV && $0.title == "iCloud" }) {
            return iCloud
        }
        if let dav = store.sources.first(where: { $0.sourceType == .calDAV }) {
            return dav
        }
        if let local = store.sources.first(where: { $0.sourceType == .local }) {
            return local
        }
        return store.defaultCalendarForNewEvents?.source ?? store.sources.first
    }

    /// 把一次工作会话写入「专注」日历；已写过则直接返回原事件 ID（幂等）
    @discardableResult
    func exportWorkSession(
        sessionID: UUID,
        title: String,
        start: Date,
        end: Date
    ) -> String? {
        guard writeEnabled, isAuthorized else { return nil }
        guard end.timeIntervalSince(start) >= 60 else { return nil }
        guard let calendar = ensureFocusCalendar() else { return nil }

        let marker = "focustomato://session/\(sessionID.uuidString)"

        // 幂等：同一个会话只写一次
        let predicate = store.predicateForEvents(
            withStart: start.addingTimeInterval(-3),
            end: end.addingTimeInterval(3),
            calendars: [calendar]
        )
        if let existing = store.events(matching: predicate).first(where: { $0.url?.absoluteString == marker }) {
            return existing.eventIdentifier
        }

        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = "专注 · \(title)"
        event.startDate = start
        event.endDate = end
        event.notes = "由「专注番茄」写入\n\(marker)"
        event.url = URL(string: marker)

        do {
            try store.save(event, span: .thisEvent)
            return event.eventIdentifier
        } catch {
            lastError = "写入日历失败：\(error.localizedDescription)"
            return nil
        }
    }

    /// 把一次课表展开后的课程写入「课表」日历；同一门课同一天只写一次
    @discardableResult
    func exportCourseOccurrence(
        courseID: UUID,
        title: String,
        location: String,
        teacher: String,
        start: Date,
        end: Date,
        calendar: Calendar = .current
    ) -> String? {
        guard isAuthorized else { return nil }
        guard let timetable = ensureCalendar(title: "课表", key: Self.timetableCalendarIDKey) else { return nil }

        let components = calendar.dateComponents([.year, .month, .day], from: start)
        let dayKey = String(
            format: "%04d%02d%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
        let marker = "focustomato://course/\(courseID.uuidString)/\(dayKey)"

        let predicate = store.predicateForEvents(
            withStart: start.addingTimeInterval(-3),
            end: end.addingTimeInterval(3),
            calendars: [timetable]
        )
        if let existing = store.events(matching: predicate).first(where: { $0.url?.absoluteString == marker }) {
            return existing.eventIdentifier
        }

        let event = EKEvent(eventStore: store)
        event.calendar = timetable
        event.title = title
        event.location = location.isEmpty ? nil : location
        event.startDate = start
        event.endDate = end
        let noteLines = [teacher.isEmpty ? nil : "教师：\(teacher)", "由「专注番茄」课表导入", marker]
            .compactMap { $0 }
            .joined(separator: "\n")
        event.notes = noteLines
        event.url = URL(string: marker)

        do {
            try store.save(event, span: .thisEvent)
            return event.eventIdentifier
        } catch {
            lastError = "写入课表失败：\(error.localizedDescription)"
            return nil
        }
    }

    /// 从「课表」日历删除指定课程的所有事件；不碰其它日历
    @discardableResult
    func deleteCourseEvents(courseIDs: Set<UUID>, from start: Date, to end: Date) -> Int {
        guard isAuthorized, !courseIDs.isEmpty else { return 0 }
        guard let identifier = UserDefaults.standard.string(forKey: Self.timetableCalendarIDKey),
              let timetable = store.calendar(withIdentifier: identifier) else { return 0 }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: [timetable])
        let targets = store.events(matching: predicate).filter { event in
            guard let courseID = Self.courseID(from: event.url) else { return false }
            return courseIDs.contains(courseID)
        }
        guard !targets.isEmpty else { return 0 }

        var removed = 0
        for event in targets {
            do {
                try store.remove(event, span: .thisEvent, commit: false)
                removed += 1
            } catch {
                lastError = "删除课表事件失败：\(error.localizedDescription)"
            }
        }
        if removed > 0 {
            do {
                try store.commit()
            } catch {
                lastError = "删除课表事件失败：\(error.localizedDescription)"
            }
        }
        return removed
    }

    /// 从 focustomato://course/<uuid>/<yyyymmdd> 里取课程 id
    static func courseID(from url: URL?) -> UUID? {
        guard let url, url.scheme == "focustomato", url.host == "course" else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard let first = parts.first else { return nil }
        return UUID(uuidString: first)
    }
}
