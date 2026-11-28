import Foundation

/// 从课表单元格文本里抽取「周次 + 单双周」，例如：
/// 「1-16周」「第3-9周」「9-16周单双周」「单周」「双周」「每周」
public struct WeekSpec: Sendable, Hashable {
    public var start: Int?
    public var end: Int?
    public var pattern: WeekPattern
    /// 去掉周次描述后的文本，用于继续拆课程名/地点/教师
    public var cleanedText: String

    public init(start: Int?, end: Int?, pattern: WeekPattern, cleanedText: String) {
        self.start = start
        self.end = end
        self.pattern = pattern
        self.cleanedText = cleanedText
    }
}

public enum WeekSpecParser {

    private struct Rule {
        let regex: NSRegularExpression
        let pattern: WeekPattern
        let hasRange: Bool
    }

    private static let rules: [Rule] = {
        func make(_ pattern: String, _ weekPattern: WeekPattern, range: Bool) -> Rule? {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
            return Rule(regex: regex, pattern: weekPattern, hasRange: range)
        }
        return [
            // 单双周：表示单周、双周都会出现（不同教师/教室轮换），按每周处理
            make("单双周", .all, range: false),
            make("(?:[（(]\\s*)?单周(?:\\s*[）)])?", .odd, range: false),
            make("(?:[（(]\\s*)?双周(?:\\s*[）)])?", .even, range: false),
            make("每周", .all, range: false),
            make("第?\\s*([0-9]{1,2})\\s*[-–—~至]\\s*([0-9]{1,2})\\s*周", .all, range: true),
        ].compactMap { $0 }
    }()

    public static func parse(_ text: String) -> WeekSpec? {
        var cleaned = text

        // 先看带范围 + 单双周后缀：「9-16周单双周」
        if let rangeSpec = parseRange(in: cleaned) {
            let tail = rangeSpec.1
            let pattern = patternSuffix(in: tail)
            cleaned = rangeSpec.2
            // 去掉紧随其后的 单双周/单周/双周
            cleaned = removePatternWords(from: cleaned)
            return WeekSpec(start: rangeSpec.0.0, end: rangeSpec.0.1, pattern: pattern, cleanedText: cleaned)
        }

        // 只有单双周描述
        for rule in rules where !rule.hasRange {
            let ns = cleaned as NSString
            let range = NSRange(location: 0, length: ns.length)
            if let match = rule.regex.firstMatch(in: cleaned, range: range) {
                cleaned = ns.replacingCharacters(in: match.range, with: "")
                return WeekSpec(start: nil, end: nil, pattern: rule.pattern, cleanedText: tidy(cleaned))
            }
        }
        return nil
    }

    /// 返回 ((start, end), 后缀文本, 去掉范围后的文本)
    private static func parseRange(in text: String) -> ((Int, Int), String, String)? {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard let regex = try? NSRegularExpression(pattern: "第?\\s*([0-9]{1,2})\\s*[-–—~至]\\s*([0-9]{1,2})\\s*周") else {
            return nil
        }
        guard let match = regex.firstMatch(in: text, range: full) else { return nil }
        let start = Int(ns.substring(with: match.range(at: 1))) ?? 0
        let end = Int(ns.substring(with: match.range(at: 2))) ?? 0
        guard start > 0, end >= start else { return nil }

        let suffixStart = match.range.location + match.range.length
        let suffix = suffixStart < ns.length
            ? ns.substring(from: suffixStart).trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        let cleaned = ns.replacingCharacters(in: match.range, with: "")
        return ((start, end), suffix, cleaned)
    }

    private static func patternSuffix(in suffix: String) -> WeekPattern {
        let head = suffix as NSString
        let range = NSRange(location: 0, length: min(12, head.length))
        let short = head.substring(with: range)
        if short.contains("单双") { return .all }
        if short.contains("(单)") || short.contains("（单）") { return .odd }
        if short.contains("(双)") || short.contains("（双）") { return .even }
        if short.contains("双周") { return .even }
        if short.contains("单周") { return .odd }
        return .all
    }

    private static func removePatternWords(from text: String) -> String {
        var result = text
        for word in ["单双周", "单周", "双周", "每周"] {
            result = result.replacingOccurrences(of: word, with: " ")
        }
        return tidy(result)
    }

    private static func tidy(_ text: String) -> String {
        text.replacingOccurrences(of: "[（(]\\s*[）)]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s{2,}", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
