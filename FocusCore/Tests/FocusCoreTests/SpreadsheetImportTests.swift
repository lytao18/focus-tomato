import XCTest
@testable import FocusCore

final class SpreadsheetImportTests: XCTestCase {

    // MARK: - 用最小 zip 写出一个真 xlsx

    func testXLSXReaderReadsSharedStringsAndMerges() throws {
        let sharedStrings = """
        <?xml version="1.0" encoding="UTF-8"?>
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="3" uniqueCount="3">
        <si><t>高等数学</t></si><si><t>A101</t></si><si><t>大学物理</t></si>
        </sst>
        """

        let sheet = """
        <?xml version="1.0" encoding="UTF-8"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <sheetData>
        <row r="1"><c r="A1" t="inlineStr"><is><t>时间</t></is></c><c r="B1" t="inlineStr"><is><t>周一</t></is></c><c r="C1" t="inlineStr"><is><t>周二</t></is></c></row>
        <row r="2"><c r="A2" t="inlineStr"><is><t>8:00-8:45</t></is></c><c r="B2" t="s"><v>0</v></c><c r="C2" t="inlineStr"><is><t>线性代数</t></is></c></row>
        <row r="3"><c r="A3" t="inlineStr"><is><t>8:55-9:40</t></is></c><c r="B3" t="s"><v>2</v></c></row>
        <row r="4"><c r="A4" t="inlineStr"><is><t>9:50-10:35</t></is></c></row>
        </sheetData>
        <mergeCells count="1"><mergeCell ref="B3:B4"/></mergeCells>
        </worksheet>
        """

        let data = Self.makeZip(files: [
            ("xl/sharedStrings.xml", sharedStrings),
            ("xl/worksheets/sheet1.xml", sheet)
        ])

        let grid = try XLSXReader.grid(from: data)
        XCTAssertEqual(grid.rows.count, 4)
        XCTAssertEqual(grid.rows[1][1], "高等数学")
        XCTAssertEqual(grid.rows[1][0], "8:00-8:45")
        XCTAssertEqual(grid.merges.count, 1)
        XCTAssertEqual(grid.merges.first?.row, 2)
        XCTAssertEqual(grid.merges.first?.rowSpan, 2)
    }

    func testXLSXNumericTimeCellBecomesClock() throws {
        let sheet = """
        <?xml version="1.0"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>
        <row r="1"><c r="A1" t="inlineStr"><is><t>周一</t></is></c><c r="B1" t="inlineStr"><is><t>周二</t></is></c></row>
        <row r="2"><c r="A2"><v>0.3333333333</v></c></row>
        </sheetData></worksheet>
        """

        let grid = try XLSXReader.grid(from: Self.makeZip(files: [
            ("xl/worksheets/sheet1.xml", sheet)
        ]))
        XCTAssertEqual(grid.rows[1][0], "8:00")
    }

    func testSpreadsheetParserExtractsWeekRangeAndPattern() {
        let rows: [[String]] = [
            ["时间", "周一", "周二"],
            ["8:00-8:45", "数据结构\n9-16周单双周 李四 机房302", ""],
            ["8:55-9:40", "大学物理\n1-8周(单) 王五 B203", ""]
        ]
        let grid = SpreadsheetGrid(rows: rows, merges: [])
        let result = SpreadsheetTimetableParser.parse(grid: grid)
        let data = result.courses.first { $0.name == "数据结构" }
        XCTAssertEqual(data?.weekStart, 9)
        XCTAssertEqual(data?.weekEnd, 16)
        XCTAssertEqual(data?.weekPattern, .all)
        XCTAssertTrue(data?.teacher.contains("李四") ?? false)
        XCTAssertTrue(data?.location.contains("机房302") ?? false)

        let physics = result.courses.first { $0.name == "大学物理" }
        XCTAssertEqual(physics?.weekStart, 1)
        XCTAssertEqual(physics?.weekEnd, 8)
        XCTAssertEqual(physics?.weekPattern, .odd)
    }

    // MARK: - 表格 → 课程

    func testSpreadsheetParserReadsWeekdayColumnsPeriodsAndMerge() {
        let rows: [[String]] = [
            ["时间", "周一", "周二", "周三", "周四", "周五"],
            ["8:00-8:45", "高等数学\nA101", "", "线性代数", "", ""],
            ["8:55-9:40", "大学物理\nB203", "", "", "", ""],
            ["9:50-10:35", "", "", "", "", ""]
        ]
        let grid = SpreadsheetGrid(
            rows: rows,
            merges: [CellMerge(row: 2, col: 1, rowSpan: 2, colSpan: 1)]
        )

        let result = SpreadsheetTimetableParser.parse(grid: grid)
        XCTAssertEqual(result.weekdayColumnCount, 5)
        XCTAssertEqual(result.periods.count, 3)
        XCTAssertEqual(result.periods[0].startMinutes, 8 * 60)
        XCTAssertEqual(result.periods[2].endMinutes, 10 * 60 + 35)

        XCTAssertEqual(result.courses.count, 3)
        let math = result.courses.first { $0.name == "高等数学" }
        XCTAssertEqual(math?.weekday, 1)
        XCTAssertEqual(math?.periodStart, 1)
        XCTAssertEqual(math?.periodEnd, 1)
        XCTAssertEqual(math?.location, "A101")
        XCTAssertEqual(math?.startMinutes, 480)

        let physics = result.courses.first { $0.name == "大学物理" }
        XCTAssertEqual(physics?.location, "B203")
        XCTAssertEqual(physics?.periodStart, 2)
        XCTAssertEqual(physics?.periodEnd, 3, "B3:B4 合并要把节次拉到第 3 节")

        XCTAssertEqual(result.courses.first { $0.name == "线性代数" }?.weekday, 3)
    }

    func testCSVGridFeedsParser() {
        let csv = """
        时间,周一,周二,周三,周四,周五
        8:00-8:45,高等数学,,线性代数,,英语
        8:55-9:40,,大学物理,,,
        """
        let grid = CSVGridReader.grid(from: csv)
        XCTAssertEqual(grid.rows.count, 3)

        let result = SpreadsheetTimetableParser.parse(grid: grid)
        XCTAssertEqual(result.courses.count, 4)
        XCTAssertTrue(result.courses.contains { $0.name == "英语" && $0.weekday == 5 })
    }

    // MARK: - 最小 zip 写入（仅 store，够读回用）

    private static func makeZip(files: [(String, String)]) -> Data {
        var output = Data()
        var central = Data()

        for (name, content) in files {
            let payload = Data(content.utf8)
            let nameData = Data(name.utf8)
            let offset = UInt32(output.count)

            output.append(u32: 0x04034b50)
            output.append(u16: 20)
            output.append(u16: 0)
            output.append(u16: 0)
            output.append(u16: 0)
            output.append(u16: 0)
            output.append(u32: 0)
            output.append(u32: UInt32(payload.count))
            output.append(u32: UInt32(payload.count))
            output.append(u16: UInt16(nameData.count))
            output.append(u16: 0)
            output.append(nameData)
            output.append(payload)

            central.append(u32: 0x02014b50)
            central.append(u16: 20)
            central.append(u16: 20)
            central.append(u16: 0)
            central.append(u16: 0)
            central.append(u16: 0)
            central.append(u16: 0)
            central.append(u32: 0)
            central.append(u32: UInt32(payload.count))
            central.append(u32: UInt32(payload.count))
            central.append(u16: UInt16(nameData.count))
            central.append(u16: 0)
            central.append(u16: 0)
            central.append(u16: 0)
            central.append(u16: 0)
            central.append(u32: 0)
            central.append(u32: offset)
            central.append(nameData)
        }

        let centralOffset = UInt32(output.count)
        output.append(central)
        output.append(u32: 0x06054b50)
        output.append(u16: 0)
        output.append(u16: 0)
        output.append(u16: UInt16(files.count))
        output.append(u16: UInt16(files.count))
        output.append(u32: UInt32(central.count))
        output.append(u32: centralOffset)
        output.append(u16: 0)
        return output
    }
}

private extension Data {
    mutating func append(u16 value: UInt16) {
        append(contentsOf: [UInt8(value & 0xff), UInt8((value >> 8) & 0xff)])
    }

    mutating func append(u32 value: UInt32) {
        append(contentsOf: [
            UInt8(value & 0xff),
            UInt8((value >> 8) & 0xff),
            UInt8((value >> 16) & 0xff),
            UInt8((value >> 24) & 0xff)
        ])
    }
}
