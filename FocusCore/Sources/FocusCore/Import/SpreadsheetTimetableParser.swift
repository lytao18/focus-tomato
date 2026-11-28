import Foundation

/// Excel / CSV 课表 → 课程草稿。规则与截图解析保持一致：找星期表头、时间列、节次推断、同格合并、拆名称/地点/教师。
public enum SpreadsheetTimetableParser {

    private static let noiseWords = ["课间", "午休", "备注", "说明", "节次", "时间", "课程表", "作息"]

    public static func parse(grid: SpreadsheetGrid) -> TimetableParseResult {
        let rows = grid.rows
        guard !rows.isEmpty else {
            return TimetableParseResult(courses: [], periods: [], weekdayColumnCount: 0)
        }

        // 1. 找表头行：出现 >= 2 个星期标签的行
        var headerRow: Int?
        var weekdayColumns: [Int: Int] = [:]
        for (rowIndex, row) in rows.enumerated() {
            var mapping: [Int: Int] = [:]
            for (col, cell) in row.enumerated() {
                if let weekday = weekdayIndex(of: cell) {
                    mapping[col] = weekday
                }
            }
            if mapping.count >= 2 {
                headerRow = rowIndex
                weekdayColumns = mapping
                break
            }
        }

        guard let headerRow, !weekdayColumns.isEmpty else {
            return TimetableParseResult(courses: [], periods: [], weekdayColumnCount: 0)
        }

        let weekdayColumnCount = weekdayColumns.count
        let minWeekdayColumn = weekdayColumns.keys.min() ?? 0

        // 2. 时间列：表头左边、命中时间格式最多的那一列
        var timeColumn: Int?
        var bestTimeHits = 0
        for col in 0..<max(1, minWeekdayColumn) {
            var hits = 0
            if headerRow + 1 < rows.count {
                for row in (headerRow + 1)..<rows.count where timeRange(of: cellText(rows, row, col)) != nil {
                    hits += 1
                }
            }
            if hits > bestTimeHits {
                bestTimeHits = hits
                timeColumn = col
            }
        }

        // 3. 逐行确定节次编号与时间
        var periodTimes: [Int: (start: Int, end: Int)] = [:]
        var rowPeriod: [Int: Int] = [:]
        var nextPeriod = 1
        for row in (headerRow + 1)..<rows.count {
            let timeText = timeColumn.map { cellText(rows, row, $0) } ?? ""
            if let range = timeRange(of: timeText) {
                rowPeriod[row] = nextPeriod
                periodTimes[nextPeriod] = range
                nextPeriod += 1
            } else if timeColumn == nil, !rowIsEmpty(rows, row) {
                // 没有时间列时，按有内容的行为一节
                rowPeriod[row] = nextPeriod
                nextPeriod += 1
            }
        }

        let periodCount = max(nextPeriod - 1, 1)
        let periods = makePeriods(count: periodCount, times: periodTimes)

        // 4. 单元格 → 课程
        var courses: [ParsedCourseDraft] = []
        var seen = Set<String>()

        for row in (headerRow + 1)..<rows.count {
            guard let startIndex = rowPeriod[row] else { continue }
            for (col, weekday) in weekdayColumns {
                let raw = cellText(rows, row, col)
                guard !raw.isEmpty, !isNoise(raw) else { continue }

                let merge = grid.merges.first { $0.row == row && $0.col == col }
                let span = max(1, merge?.rowSpan ?? 1)
                var endIndex = startIndex + span - 1
                if span > 1 {
                    for extra in 1..<span {
                        if let index = rowPeriod[row + extra] {
                            endIndex = max(endIndex, index)
                        }
                    }
                }
                endIndex = min(max(endIndex, startIndex), periodCount)

                let rawText = clean(raw)
                let weekSpec = WeekSpecParser.parse(rawText)
                let text = weekSpec?.cleanedText ?? rawText
                let parts = TimetableParser.splitCellText(text)
                let name = parts.name.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { continue }

                let key = "\(weekday)-\(startIndex)-\(name)"
                guard seen.insert(key).inserted else { continue }

                let startMinutes = periods.indices.contains(startIndex - 1)
                    ? periods[startIndex - 1].startMinutes : nil
                let endMinutes = periods.indices.contains(endIndex - 1)
                    ? periods[endIndex - 1].endMinutes : nil

                courses.append(
                    ParsedCourseDraft(
                        name: name,
                        weekday: weekday,
                        periodStart: startIndex,
                        periodEnd: endIndex,
                        startMinutes: startMinutes,
                        endMinutes: endMinutes,
                        location: parts.location,
                        teacher: parts.teacher,
                        weekStart: weekSpec?.start,
                        weekEnd: weekSpec?.end,
                        weekPattern: weekSpec?.pattern ?? .all,
                        rawText: rawText
                    )
                )
            }
        }

        courses.sort { lhs, rhs in
            if lhs.weekday != rhs.weekday { return lhs.weekday < rhs.weekday }
            return lhs.periodStart < rhs.periodStart
        }

        return TimetableParseResult(
            courses: courses,
            periods: periods,
            weekdayColumnCount: weekdayColumnCount
        )
    }

    // MARK: - 辅助

    private static func cellText(_ rows: [[String]], _ row: Int, _ col: Int) -> String {
        guard rows.indices.contains(row), rows[row].indices.contains(col) else { return "" }
        return rows[row][col].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func rowIsEmpty(_ rows: [[String]], _ row: Int) -> Bool {
        rows[row].allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private static func clean(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_x000D_", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isNoise(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        if noiseWords.contains(where: { trimmed.contains($0) }) { return true }
        if trimmed.range(of: "^[0-9一二三四五六七八九十]+$", options: .regularExpression) != nil {
            return true
        }
        if timeRange(of: trimmed) != nil, trimmed.count <= 16 { return true }
        return false
    }

    private static func weekdayIndex(of text: String) -> Int? {
        guard let match = text.range(of: "(?:周|星期)[一二三四五六日天]", options: .regularExpression) else {
            return nil
        }
        let token = String(text[match])
        switch token.suffix(1) {
        case "一": return 1
        case "二": return 2
        case "三": return 3
        case "四": return 4
        case "五": return 5
        case "六": return 6
        case "日", "天": return 7
        default: return nil
        }
    }

    /// 支持 08:00-08:45、8:00~8:45、8:00 8:45、两行时间
    private static func timeRange(of text: String) -> (start: Int, end: Int)? {
        guard !text.isEmpty else { return nil }
        let pattern = "(\\d{1,2})\\s*[:：]\\s*(\\d{2})"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return nil }

        func minutes(_ match: NSTextCheckingResult) -> Int? {
            guard let hourRange = Range(match.range(at: 1), in: text),
                  let minuteRange = Range(match.range(at: 2), in: text),
                  let hour = Int(text[hourRange]), let minute = Int(text[minuteRange]) else {
                return nil
            }
            return hour * 60 + minute
        }

        guard let start = minutes(matches[0]) else { return nil }
        if matches.count >= 2, let end = minutes(matches[1]), end > start {
            return (start, end)
        }
        return (start, start + 45)
    }

    private static func makePeriods(count: Int, times: [Int: (start: Int, end: Int)]) -> [ParsedPeriod] {
        guard !times.isEmpty else {
            var periods = TimetableParser.defaultPeriods()
            if count > periods.count {
                var cursor = periods.last?.endMinutes ?? (17 * 60 + 40)
                for index in (periods.count + 1)...count {
                    let start = cursor + 10
                    periods.append(ParsedPeriod(index: index, startMinutes: start, endMinutes: start + 45, source: .template))
                    cursor = start + 45
                }
            }
            return Array(periods.prefix(max(count, periods.count)))
        }

        var periods: [ParsedPeriod] = []
        for index in 1...max(count, 1) {
            if let time = times[index] {
                periods.append(
                    ParsedPeriod(index: index, startMinutes: time.start, endMinutes: time.end, source: .ocr)
                )
            } else {
                let fallbackStart = periods.last.map { $0.endMinutes + 10 } ?? (8 * 60)
                periods.append(
                    ParsedPeriod(index: index, startMinutes: fallbackStart, endMinutes: fallbackStart + 45, source: .default)
                )
            }
        }
        return periods
    }
}
