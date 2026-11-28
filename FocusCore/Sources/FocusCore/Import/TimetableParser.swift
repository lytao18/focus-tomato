import Foundation

/// 一行 OCR 文字及其归一化位置（原点左上，0–1）
public struct TextBlock: Sendable, Hashable {
    public let text: String
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(text: String, x: Double, y: Double, width: Double, height: Double) {
        self.text = text
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var centerX: Double { x + width / 2 }
    public var centerY: Double { y + height / 2 }
}

/// 解析出来的一节课（待人工校正）
public struct ParsedCourseDraft: Sendable, Identifiable, Hashable {
    public var id: UUID = UUID()
    public var name: String
    public var weekday: Int
    public var periodStart: Int
    public var periodEnd: Int
    public var startMinutes: Int?
    public var endMinutes: Int?
    public var location: String
    public var teacher: String
    public var weekStart: Int?
    public var weekEnd: Int?
    public var weekPattern: WeekPattern
    public var rawText: String

    public init(
        name: String,
        weekday: Int,
        periodStart: Int,
        periodEnd: Int,
        startMinutes: Int? = nil,
        endMinutes: Int? = nil,
        location: String = "",
        teacher: String = "",
        weekStart: Int? = nil,
        weekEnd: Int? = nil,
        weekPattern: WeekPattern = .all,
        rawText: String = ""
    ) {
        self.name = name
        self.weekday = weekday
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
        self.location = location
        self.teacher = teacher
        self.weekStart = weekStart
        self.weekEnd = weekEnd
        self.weekPattern = weekPattern
        self.rawText = rawText
    }
}

/// 解析出来的一节作息时间
public struct ParsedPeriod: Sendable, Hashable {
    public var index: Int
    public var startMinutes: Int
    public var endMinutes: Int
    public var source: PeriodSource

    public init(index: Int, startMinutes: Int, endMinutes: Int, source: PeriodSource) {
        self.index = index
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
        self.source = source
    }
}

public struct TimetableParseResult: Sendable {
    public var courses: [ParsedCourseDraft]
    public var periods: [ParsedPeriod]
    public var weekdayColumnCount: Int

    public init(courses: [ParsedCourseDraft], periods: [ParsedPeriod], weekdayColumnCount: Int) {
        self.courses = courses
        self.periods = periods
        self.weekdayColumnCount = weekdayColumnCount
    }
}

/// 解析过程中的一个单元格
private struct RawCell {
    var text: String
    var weekday: Int
    var periodStart: Int
    var periodEnd: Int
    var start: Int?
    var end: Int?
    var y: Double
    var bottom: Double
}

/// 从 OCR 文本块重建课表网格。纯逻辑，不依赖 Vision，方便单测。
public enum TimetableParser {

    private static let weekdayRegex = try! NSRegularExpression(pattern: "(?:周|星期)([一二三四五六日天])")
    private static let timeRegex = try! NSRegularExpression(pattern: "(\\d{1,2})[:：](\\d{2})")
    private static let noiseKeywords = ["课程表", "课表", "作息时间", "时间表", "教师", "教室", "星期", "学期", "备注"]

    public static func parse(blocks: [TextBlock]) -> TimetableParseResult {
        let trimmed = blocks.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        // 1. 星期表头
        var weekdayCenters: [Int: Double] = [:]
        var headerBottom: Double = 0

        for block in trimmed {
            let nsText = block.text as NSString
            let matches = weekdayRegex.matches(
                in: block.text,
                range: NSRange(location: 0, length: nsText.length)
            )
            guard !matches.isEmpty, block.text.count <= 40 else { continue }

            for match in matches {
                guard match.numberOfRanges >= 2 else { continue }
                let label = nsText.substring(with: match.range(at: 1))
                guard let weekday = weekdayIndex(for: label) else { continue }
                let ratio = Double(match.range.location) / Double(max(1, nsText.length))
                let x = block.x + ratio * block.width
                if weekdayCenters[weekday] == nil {
                    weekdayCenters[weekday] = x
                }
            }
            headerBottom = max(headerBottom, block.y + block.height)
        }

        // 2. 左侧时间列
        struct TimeAnchor {
            let y: Double
            let start: Int
            let end: Int
        }

        var anchors: [TimeAnchor] = []
        for block in trimmed where block.centerX < 0.28 {
            guard let times = parseTimes(block.text) else { continue }
            anchors.append(TimeAnchor(y: block.centerY, start: times.0, end: times.1))
        }
        anchors.sort { $0.y < $1.y }

        // 3. 课程单元格
        var rawCells: [RawCell] = []

        let sortedWeekdayColumns = weekdayCenters
            .sorted { $0.value < $1.value }
            .map { (weekday: $0.key, x: $0.value) }
        let hasHeader = !sortedWeekdayColumns.isEmpty

        // 没有表头时，用课程块的 x 聚类推列
        let fallbackColumns: [Double] = hasHeader ? [] : clusterColumns(trimmed.filter { $0.centerX > 0.15 })

        for block in trimmed {
            guard block.centerX > 0.15 else { continue }
            let text = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count >= 2 else { continue }
            guard !isNoise(text) else { continue }
            if weekdayRegex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil,
               text.count <= 10 {
                continue
            }
            if hasHeader, block.centerY <= headerBottom { continue }
            if parseTimes(text) != nil { continue }

            let weekday = nearestWeekday(
                x: block.centerX,
                columns: sortedWeekdayColumns,
                fallback: fallbackColumns
            )

            var periodStart = 1
            var periodEnd = 1
            var startMinutes: Int?
            var endMinutes: Int?

            if anchors.isEmpty {
                periodStart = 1
                periodEnd = 1
            } else {
                let overlapping = anchors.enumerated().filter { _, anchor in
                    anchor.y >= block.y - 0.015 && anchor.y <= block.y + block.height + 0.015
                }
                if let first = overlapping.first, let last = overlapping.last {
                    periodStart = first.offset + 1
                    periodEnd = last.offset + 1
                    startMinutes = first.element.start
                    endMinutes = last.element.end
                } else {
                    let nearest = anchors.enumerated().min { lhs, rhs in
                        abs(lhs.element.y - block.centerY) < abs(rhs.element.y - block.centerY)
                    }
                    if let nearest {
                        periodStart = nearest.offset + 1
                        periodEnd = nearest.offset + 1
                        startMinutes = nearest.element.start
                        endMinutes = nearest.element.end
                    }
                }
            }

            if anchors.isEmpty {
                // 没有时间列：按 y 聚成行
                let rowIndex = rowIndex(for: block, among: trimmed, minY: headerBottom)
                periodStart = rowIndex
                periodEnd = rowIndex
            }

            rawCells.append(
                RawCell(
                    text: block.text,
                    weekday: weekday,
                    periodStart: periodStart,
                    periodEnd: periodEnd,
                    start: startMinutes,
                    end: endMinutes,
                    y: block.y,
                    bottom: block.y + block.height
                )
            )
        }

        // 3.5 同一个格子里的多行文字（课名/教室/教师）合并成一个单元格
        var mergedCells: [RawCell] = []
        for cell in rawCells {
            if let index = mergedCells.firstIndex(where: { existing in
                existing.weekday == cell.weekday
                    && existing.periodStart == cell.periodStart
                    && existing.periodEnd == cell.periodEnd
                    && cell.y <= existing.bottom + 0.035
                    && cell.bottom >= existing.y - 0.035
            }) {
                mergedCells[index].text += "\n" + cell.text
                mergedCells[index].y = min(mergedCells[index].y, cell.y)
                mergedCells[index].bottom = max(mergedCells[index].bottom, cell.bottom)
            } else {
                mergedCells.append(cell)
            }
        }

        // 4. 文本拆成 课程名 / 地点 / 教师
        var courses: [ParsedCourseDraft] = []
        var seen = Set<String>()
        for cell in mergedCells {
            let weekSpec = WeekSpecParser.parse(cell.text)
            let text = weekSpec?.cleanedText ?? cell.text
            let parts = splitCellText(text)
            guard !parts.name.isEmpty else { continue }
            let key = "\(parts.name)-\(cell.weekday)-\(cell.periodStart)"
            guard !seen.contains(key) else { continue }
            seen.insert(key)

            courses.append(
                ParsedCourseDraft(
                    name: parts.name,
                    weekday: cell.weekday,
                    periodStart: cell.periodStart,
                    periodEnd: cell.periodEnd,
                    startMinutes: cell.start,
                    endMinutes: cell.end,
                    location: parts.location,
                    teacher: parts.teacher,
                    weekStart: weekSpec?.start,
                    weekEnd: weekSpec?.end,
                    weekPattern: weekSpec?.pattern ?? .all,
                    rawText: cell.text
                )
            )
        }

        courses.sort { lhs, rhs in
            if lhs.weekday != rhs.weekday { return lhs.weekday < rhs.weekday }
            return lhs.periodStart < rhs.periodStart
        }

        // 5. 作息时间
        let periods: [ParsedPeriod]
        if anchors.isEmpty {
            periods = defaultPeriods()
        } else {
            periods = anchors.enumerated().map { offset, anchor in
                ParsedPeriod(
                    index: offset + 1,
                    startMinutes: anchor.start,
                    endMinutes: anchor.end,
                    source: .ocr
                )
            }
        }

        return TimetableParseResult(
            courses: courses,
            periods: periods,
            weekdayColumnCount: max(weekdayCenters.count, fallbackColumns.count)
        )
    }

    // MARK: - 工具

    private static func weekdayIndex(for label: String) -> Int? {
        switch label {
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

    /// 返回（开始分钟，结束分钟）
    private static func parseTimes(_ text: String) -> (Int, Int)? {
        let nsText = text as NSString
        let matches = timeRegex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else { return nil }

        var values: [Int] = []
        for match in matches {
            guard match.numberOfRanges >= 3 else { continue }
            let hour = Int(nsText.substring(with: match.range(at: 1))) ?? 0
            let minute = Int(nsText.substring(with: match.range(at: 2))) ?? 0
            guard (0...23).contains(hour), (0...59).contains(minute) else { continue }
            values.append(hour * 60 + minute)
        }
        guard let first = values.first else { return nil }
        let second = values.count > 1 ? values[1] : first + 45
        return (first, max(first + 5, second))
    }

    private static func isNoise(_ text: String) -> Bool {
        if noiseKeywords.contains(where: { text.contains($0) }) { return true }
        if text.range(of: "^\\d{1,2}:\\d{2}", options: .regularExpression) != nil { return true }
        return false
    }

    private static func nearestWeekday(
        x: Double,
        columns: [(weekday: Int, x: Double)],
        fallback: [Double]
    ) -> Int {
        if columns.isEmpty {
            guard !fallback.isEmpty else { return 1 }
            var bestIndex = 0
            var bestDistance = Double.greatestFiniteMagnitude
            for (index, center) in fallback.enumerated() {
                let distance = abs(center - x)
                if distance < bestDistance {
                    bestDistance = distance
                    bestIndex = index
                }
            }
            return min(7, bestIndex + 1)
        }

        var bestWeekday = columns[0].weekday
        var bestDistance = Double.greatestFiniteMagnitude
        for column in columns {
            let distance = abs(column.x - x)
            if distance < bestDistance {
                bestDistance = distance
                bestWeekday = column.weekday
            }
        }
        return min(7, max(1, bestWeekday))
    }

    private static func clusterColumns(_ blocks: [TextBlock]) -> [Double] {
        let centers = blocks.map(\.centerX).sorted()
        guard !centers.isEmpty else { return [] }
        var clusters: [Double] = [centers[0]]
        for center in centers.dropFirst() {
            if let last = clusters.last, abs(center - last) < 0.08 {
                continue
            } else {
                clusters.append(center)
            }
        }
        return clusters
    }

    private static func rowIndex(for block: TextBlock, among blocks: [TextBlock], minY: Double) -> Int {
        let rows = blocks
            .filter { $0.centerX > 0.15 && $0.centerY > minY }
            .map(\.centerY)
            .sorted()

        var clusters: [Double] = []
        for y in rows {
            if let last = clusters.last, abs(y - last) < 0.05 { continue }
            clusters.append(y)
        }

        var index = 1
        for (offset, center) in clusters.enumerated() {
            if abs(center - block.centerY) <= 0.06 {
                index = offset + 1
                break
            }
            if center < block.centerY {
                index = offset + 2
            }
        }
        return max(1, index)
    }

    /// 把一格文本拆成 课程名 / 地点 / 教师（供导入页“按原文重填”使用）
    public static func splitCell(_ text: String) -> (name: String, location: String, teacher: String) {
        splitCellText(text)
    }

    static func splitCellText(_ text: String) -> (name: String, location: String, teacher: String) {
        let cleaned = text
            .replacingOccurrences(of: "｜", with: "\n")
            .replacingOccurrences(of: "|", with: "\n")
            .replacingOccurrences(of: "／", with: "\n")
            .replacingOccurrences(of: " / ", with: "\n")
            .replacingOccurrences(of: "，", with: "\n")
            .replacingOccurrences(of: "、", with: "\n")
            .replacingOccurrences(of: "；", with: "\n")
            .replacingOccurrences(of: ";", with: "\n")

        let lines = cleaned
            .components(separatedBy: CharacterSet.newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard let first = lines.first else { return ("", "", "") }
        var name = first
        var location = ""
        var teacher = ""
        var pending: [String] = []

        // “高等数学（张三）”：括号里的内容按 教室/教师 归类
        if let match = name.range(of: "[（(][^）)]{1,12}[）)]", options: .regularExpression) {
            let inner = String(name[match])
                .trimmingCharacters(in: CharacterSet(charactersIn: "（）()"))
                .trimmingCharacters(in: .whitespaces)
            name = name.replacingCharacters(in: match, with: "").trimmingCharacters(in: .whitespaces)
            if !inner.isEmpty {
                if isRoomLike(inner) { location = inner } else { teacher = inner }
            }
        }

        // 第一行里用空格隔开多段：高等数学 A101 张三
        let firstTokens = name
            .split(whereSeparator: { $0 == " " || $0 == "\t" })
            .map(String.init)
        if firstTokens.count > 1 {
            name = firstTokens[0]
            pending.append(contentsOf: firstTokens.dropFirst())
        } else if location.isEmpty, let split = splitTrailingRoom(from: name) {
            // “高等数学A101”“数据结构机房302”这种连写
            name = split.name
            location = split.room
        }

        pending.append(contentsOf: lines.dropFirst())

        for raw in pending {
            let token = stripTeacherPrefix(raw)
            if token.isEmpty { continue }
            if isRoomLike(token) {
                if location.isEmpty {
                    location = token
                } else if teacher.isEmpty {
                    teacher = token
                }
            } else if teacher.isEmpty {
                teacher = token
            } else if location.isEmpty {
                location = token
            }
        }

        return (name.trimmingCharacters(in: .whitespaces), location, teacher)
    }

    /// 从课程名尾部切出教室（连写、无分隔符时）
    private static func splitTrailingRoom(from name: String) -> (name: String, room: String)? {
        let keywords = ["机房", "教室", "实验室", "实验楼", "阶梯教室", "操场", "体育馆", "报告厅", "会议室", "教学楼"]
        for keyword in keywords {
            if let range = name.range(of: keyword, options: .backwards), range.lowerBound > name.startIndex {
                let room = String(name[range.lowerBound...]).trimmingCharacters(in: .whitespaces)
                if isRoomLike(room) {
                    let head = String(name[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                    if !head.isEmpty { return (head, room) }
                }
            }
        }
        guard let match = name.range(of: "[A-Za-z]?[0-9]{1,4}(-[0-9]{1,4})?$", options: .regularExpression),
              match.lowerBound > name.startIndex else { return nil }
        let room = String(name[match])
        let head = String(name[..<match.lowerBound]).trimmingCharacters(in: .whitespaces)
        guard !head.isEmpty else { return nil }
        return (head, room)
    }

    /// 去掉“教师：”“老师:”这类前缀
    private static func stripTeacherPrefix(_ token: String) -> String {
        let trimmed = token.trimmingCharacters(in: .whitespaces)
        for prefix in ["教师：", "教师:", "老师：", "老师:", "授课教师：", "授课教师:"] {
            if trimmed.hasPrefix(prefix) {
                return String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return trimmed
    }

    private static func isRoomLike(_ line: String) -> Bool {
        let keywords = ["楼", "室", "号", "校区", "栋", "座", "机房", "教室", "实验", "馆", "场", "厅", "中心", "阶梯"]
        if keywords.contains(where: { line.contains($0) }) {
            return true
        }
        // 高数 A101 / 机房 302 / 3-201 这类"编号结尾"的位置
        if line.range(of: "[0-9]{1,4}(-[0-9]{1,4})?$", options: .regularExpression) != nil {
            return true
        }
        return false
    }

    public static func defaultPeriods() -> [ParsedPeriod] {
        let defaults: [(Int, Int, Int)] = [
            (1, 8 * 60, 8 * 60 + 45),
            (2, 8 * 60 + 55, 9 * 60 + 40),
            (3, 10 * 60, 10 * 60 + 45),
            (4, 10 * 60 + 55, 11 * 60 + 40),
            (5, 14 * 60, 14 * 60 + 45),
            (6, 14 * 60 + 55, 15 * 60 + 40),
            (7, 16 * 60, 16 * 60 + 45),
            (8, 16 * 60 + 55, 17 * 60 + 40)
        ]
        return defaults.map { ParsedPeriod(index: $0.0, startMinutes: $0.1, endMinutes: $0.2, source: .default) }
    }
}
