import XCTest
@testable import FocusCore

final class TimetableParserTests: XCTestCase {

    private func header(_ weekday: String, x: Double) -> TextBlock {
        TextBlock(text: weekday, x: x, y: 0.03, width: 0.08, height: 0.04)
    }

    private func time(_ text: String, y: Double) -> TextBlock {
        TextBlock(text: text, x: 0.01, y: y, width: 0.14, height: 0.04)
    }

    private func cell(_ text: String, x: Double, y: Double) -> TextBlock {
        TextBlock(text: text, x: x, y: y, width: 0.12, height: 0.05)
    }

    // 有表头、有时间列：星期与节次都应解析正确
    func testParseGridWithTimes() {
        let blocks = [
            header("周一", x: 0.18),
            header("周二", x: 0.38),
            time("08:00-08:45", y: 0.18),
            time("08:55-09:40", y: 0.30),
            cell("高等数学\nA101", x: 0.16, y: 0.18),
            cell("线性代数\n张三", x: 0.36, y: 0.30)
        ]

        let result = TimetableParser.parse(blocks: blocks)

        XCTAssertEqual(result.courses.count, 2)
        XCTAssertEqual(result.weekdayColumnCount, 2)

        let first = result.courses[0]
        XCTAssertEqual(first.name, "高等数学")
        XCTAssertEqual(first.weekday, 1)
        XCTAssertEqual(first.periodStart, 1)
        XCTAssertEqual(first.startMinutes, 8 * 60)
        XCTAssertEqual(first.endMinutes, 8 * 60 + 45)
        XCTAssertEqual(first.location, "A101")

        let second = result.courses[1]
        XCTAssertEqual(second.name, "线性代数")
        XCTAssertEqual(second.weekday, 2)
        XCTAssertEqual(second.periodStart, 2)
        XCTAssertEqual(second.startMinutes, 8 * 60 + 55)
        XCTAssertEqual(second.teacher, "张三")

        XCTAssertEqual(result.periods.count, 2)
        XCTAssertEqual(result.periods[0].source, .ocr)
    }

    // 没有时间列：课程仍能解析，作息回退默认值并标 default
    func testParseWithoutTimeColumn() {
        let blocks = [
            header("周一", x: 0.18),
            header("周二", x: 0.38),
            cell("大学英语", x: 0.16, y: 0.12),
            cell("体育", x: 0.36, y: 0.12)
        ]

        let result = TimetableParser.parse(blocks: blocks)

        XCTAssertEqual(result.courses.count, 2)
        XCTAssertEqual(result.courses[0].periodStart, 1)
        XCTAssertNil(result.courses[0].startMinutes)
        XCTAssertEqual(result.periods.count, 8)
        XCTAssertEqual(result.periods[0].source, .default)
        XCTAssertEqual(result.periods[0].startMinutes, 8 * 60)
    }

    // 噪声（表头标题、时间）不会变成课程
    func testNoiseFiltered() {
        let blocks = [
            TextBlock(text: "2026 秋季课程表", x: 0.3, y: 0.005, width: 0.3, height: 0.03),
            header("周一", x: 0.18),
            time("08:00-08:45", y: 0.18),
            cell("大学物理", x: 0.16, y: 0.18)
        ]

        let result = TimetableParser.parse(blocks: blocks)
        XCTAssertEqual(result.courses.count, 1)
        XCTAssertEqual(result.courses[0].name, "大学物理")
    }

    // 地点/教师的多种写法
    func testSplitCellVariants() {
        let a = TimetableParser.splitCell("高等数学（张三）A101")
        XCTAssertEqual(a.name, "高等数学")
        XCTAssertEqual(a.teacher, "张三")
        XCTAssertEqual(a.location, "A101")

        let b = TimetableParser.splitCell("数据结构 / 机房302 / 李四")
        XCTAssertEqual(b.name, "数据结构")
        XCTAssertEqual(b.location, "机房302")
        XCTAssertEqual(b.teacher, "李四")

        let c = TimetableParser.splitCell("大学物理\n教师：王五\nB203")
        XCTAssertEqual(c.name, "大学物理")
        XCTAssertEqual(c.teacher, "王五")
        XCTAssertEqual(c.location, "B203")

        let d = TimetableParser.splitCell("体育 操场")
        XCTAssertEqual(d.name, "体育")
        XCTAssertEqual(d.location, "操场")
    }
}
