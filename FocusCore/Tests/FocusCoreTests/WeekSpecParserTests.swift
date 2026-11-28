import XCTest
@testable import FocusCore

final class WeekSpecParserTests: XCTestCase {

    func testRangeWithAlternatingSuffix() {
        let spec = WeekSpecParser.parse("9-16周单双周  张以哲  6104")
        XCTAssertEqual(spec?.start, 9)
        XCTAssertEqual(spec?.end, 16)
        XCTAssertEqual(spec?.pattern, .all)
        XCTAssertFalse(spec?.cleanedText.contains("周") ?? true)
        XCTAssertTrue(spec?.cleanedText.contains("张以哲") ?? false)
        XCTAssertTrue(spec?.cleanedText.contains("6104") ?? false)
    }

    func testRangeWithOddMark() {
        let spec = WeekSpecParser.parse("高等数学 1-8周(单) A101")
        XCTAssertEqual(spec?.start, 1)
        XCTAssertEqual(spec?.end, 8)
        XCTAssertEqual(spec?.pattern, .odd)
        XCTAssertTrue(spec?.cleanedText.contains("高等数学") ?? false)
        XCTAssertTrue(spec?.cleanedText.contains("A101") ?? false)
    }

    func testRangeWithEvenWord() {
        let spec = WeekSpecParser.parse("第 3 - 12 周 双周 机房302")
        XCTAssertEqual(spec?.start, 3)
        XCTAssertEqual(spec?.end, 12)
        XCTAssertEqual(spec?.pattern, .even)
        XCTAssertTrue(spec?.cleanedText.contains("机房302") ?? false)
    }

    func testPatternOnly() {
        let spec = WeekSpecParser.parse("体育 单周 操场")
        XCTAssertNil(spec?.start)
        XCTAssertNil(spec?.end)
        XCTAssertEqual(spec?.pattern, .odd)
        XCTAssertTrue(spec?.cleanedText.contains("体育") ?? false)
    }

    func testBareAlternatingMeansEveryWeek() {
        let spec = WeekSpecParser.parse("单双周 高等数学 A101")
        XCTAssertEqual(spec?.pattern, .all)
        XCTAssertNil(spec?.start)
        XCTAssertTrue(spec?.cleanedText.contains("高等数学") ?? false)
    }

    func testNoWeekSpec() {
        XCTAssertNil(WeekSpecParser.parse("数据结构 A101 李四"))
    }

    func testCourseIsActive() {
        let course = Course(semesterID: UUID(), name: "测试", weekStart: 3, weekEnd: 9)
        XCTAssertFalse(course.isActive(in: 2))
        XCTAssertTrue(course.isActive(in: 3))
        XCTAssertTrue(course.isActive(in: 9))
        XCTAssertFalse(course.isActive(in: 10))

        course.weekPattern = .odd
        XCTAssertTrue(course.isActive(in: 5))
        XCTAssertFalse(course.isActive(in: 6))

        course.weekPattern = .even
        XCTAssertFalse(course.isActive(in: 5))
        XCTAssertTrue(course.isActive(in: 6))
    }
}
