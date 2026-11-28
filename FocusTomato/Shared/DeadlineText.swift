import Foundation

/// 截止时间的统一文案：今天 18:00 / 明天 09:00 / 11-25 09:00 / 已逾期 2 小时
enum DeadlineText {

    /// 明确写出还有多久：还有 2 天 4 小时 / 还有 40 分钟 / 已逾期 3 小时
    static func remaining(_ deadline: Date, now: Date = .now) -> String {
        let interval = deadline.timeIntervalSince(now)
        if interval <= 0 {
            return "已逾期 " + duration(-interval)
        }
        if interval < 60 {
            return "不到 1 分钟"
        }
        return "还有 " + duration(interval)
    }

    /// 只显示具体时刻：今天 18:00 / 明天 09:00 / 11-25 09:00
    static func short(_ deadline: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let interval = deadline.timeIntervalSince(now)
        if interval < 0 {
            return "已逾期 " + duration(-interval)
        }
        if calendar.isDate(deadline, inSameDayAs: now) {
            return "今天 " + deadline.formatted(date: .omitted, time: .shortened)
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
           calendar.isDate(deadline, inSameDayAs: tomorrow) {
            return "明天 " + deadline.formatted(date: .omitted, time: .shortened)
        }
        return deadline.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute())
    }

    /// 是否已逾期
    static func isOverdue(_ deadline: Date, now: Date = .now) -> Bool {
        deadline < now
    }

    static func duration(_ interval: TimeInterval) -> String {
        let total = Int(abs(interval))
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        if days > 0 {
            return hours > 0 ? "\(days) 天 \(hours) 小时" : "\(days) 天"
        }
        if hours > 0 {
            return minutes > 0 ? "\(hours) 小时 \(minutes) 分钟" : "\(hours) 小时"
        }
        return "\(max(1, minutes)) 分钟"
    }

    /// 分钟数转「1 小时 20 分钟」
    static func minutesText(_ seconds: Int) -> String {
        let minutes = Int((Double(max(0, seconds)) / 60).rounded())
        if minutes == 0 { return "0 分钟" }
        if minutes < 60 { return "\(minutes) 分钟" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) 小时" : "\(hours) 小时 \(rest) 分钟"
    }
}
