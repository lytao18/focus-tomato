import Foundation
import Compression

/// 表格里被合并的单元格区域（左上角坐标 + 跨行跨列数）
public struct CellMerge: Sendable, Hashable {
    public var row: Int
    public var col: Int
    public var rowSpan: Int
    public var colSpan: Int

    public init(row: Int, col: Int, rowSpan: Int, colSpan: Int) {
        self.row = row
        self.col = col
        self.rowSpan = rowSpan
        self.colSpan = colSpan
    }
}

/// 从 Excel / CSV 读出来的二维表格
public struct SpreadsheetGrid: Sendable {
    public var rows: [[String]]
    public var merges: [CellMerge]

    public init(rows: [[String]], merges: [CellMerge] = []) {
        self.rows = rows
        self.merges = merges
    }
}

public enum SpreadsheetError: LocalizedError {
    case unreadable
    case missingSheet
    case emptySheet

    public var errorDescription: String? {
        switch self {
        case .unreadable: return "这个文件不是有效的 .xlsx，可以另存为 xlsx 或 CSV 再试。"
        case .missingSheet: return "文件里没找到工作表。"
        case .emptySheet: return "工作表是空的。"
        }
    }
}

/// 最小可用的 xlsx 读取器：只负责“读第一张表 + 共享字符串 + 合并单元格”，不做样式、公式求值。
/// 不引入第三方依赖，直接解析 zip（store / deflate）和 sheet XML。
public enum XLSXReader {

    private static let weekdayTokens = ["周一", "周二", "周三", "周四", "周五", "周六", "周七", "周日", "周天",
                                        "星期一", "星期二", "星期三", "星期四", "星期五", "星期六", "星期天", "星期日"]

    private static func weekdayScore(in rows: [[String]]) -> Int {
        var hits = 0
        for row in rows.prefix(12) {
            for cell in row {
                let trimmed = cell.trimmingCharacters(in: .whitespacesAndNewlines)
                if weekdayTokens.contains(where: { trimmed.contains($0) }) {
                    hits += 1
                }
            }
        }
        return hits
    }

    public static func grid(from data: Data) throws -> SpreadsheetGrid {
        let zip = try ZipFile(data: data)
        guard let sheetEntry = zip.firstEntry(matching: "xl/worksheets/sheet") else {
            throw SpreadsheetError.missingSheet
        }

        var shared: [String] = []
        if let entry = zip.firstEntry(matching: "xl/sharedStrings.xml"),
           let xmlData = try? zip.data(for: entry) {
            shared = SharedStringsParser.parse(data: xmlData)
        }

        _ = sheetEntry

        // 工作表可能不止一张（说明/作息/课表），挑“星期表头最多”的那张
        var best: SpreadsheetGrid?
        var bestScore = 0
        var firstNonEmpty: SpreadsheetGrid?

        for entry in zip.entries where entry.name.hasPrefix("xl/worksheets/")
            && entry.name.hasSuffix(".xml")
            && !entry.name.contains("_rels") {
            guard let sheetData = try? zip.data(for: entry),
                  let sheet = try? SheetParser.parse(data: sheetData, sharedStrings: shared),
                  !sheet.rows.isEmpty else { continue }
            let grid = SpreadsheetGrid(rows: sheet.rows, merges: sheet.merges)
            if firstNonEmpty == nil { firstNonEmpty = grid }
            let score = weekdayScore(in: sheet.rows)
            if score > bestScore {
                bestScore = score
                best = grid
            }
        }

        if let best { return best }
        if let firstNonEmpty { return firstNonEmpty }
        throw SpreadsheetError.emptySheet
    }
}

// MARK: - CSV

public enum CSVGridReader {
    public static func grid(from text: String) -> SpreadsheetGrid {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rawLines = normalized.components(separatedBy: "\n").filter { !$0.isEmpty }
        guard let head = rawLines.first else { return SpreadsheetGrid(rows: []) }

        let delimiter: Character = {
            if head.contains("\t") { return "\t" }
            if head.contains(";") && !head.contains(",") { return ";" }
            return ","
        }()

        let lines = rawLines.map { parseLine($0, delimiter: delimiter) }
        let maxColumns = lines.map(\.count).max() ?? 0
        let rows = lines.map { row -> [String] in
            row + Array(repeating: "", count: max(0, maxColumns - row.count))
        }
        return SpreadsheetGrid(rows: rows)
    }

    private static func parseLine(_ line: String, delimiter: Character) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        var index = line.startIndex

        while index < line.endIndex {
            let char = line[index]
            if char == "\"" {
                let next = line.index(after: index)
                if inQuotes, next < line.endIndex, line[next] == "\"" {
                    current.append("\"")
                    index = line.index(after: next)
                    continue
                }
                inQuotes.toggle()
            } else if char == delimiter && !inQuotes {
                fields.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(char)
            }
            index = line.index(after: index)
        }
        fields.append(current.trimmingCharacters(in: .whitespaces))
        return fields
    }
}

// MARK: - ZIP

private struct ZipEntry {
    let name: String
    let method: UInt16
    let compressedSize: Int
    let uncompressedSize: Int
    let localHeaderOffset: Int
}

private struct ZipFile {
    let bytes: [UInt8]
    let entries: [ZipEntry]

    init(data: Data) throws {
        bytes = [UInt8](data)
        entries = try Self.readEntries(bytes)
    }

    func firstEntry(matching prefix: String) -> ZipEntry? {
        entries.first { entry in
            entry.name.hasPrefix(prefix)
                && entry.name.hasSuffix(".xml")
                && !entry.name.contains("_rels")
        }
    }

    func data(for entry: ZipEntry) throws -> Data {
        let header = entry.localHeaderOffset
        guard header + 30 <= bytes.count,
              bytes[header] == 0x50, bytes[header + 1] == 0x4b,
              bytes[header + 2] == 0x03, bytes[header + 3] == 0x04 else {
            throw SpreadsheetError.unreadable
        }
        let nameLength = Int(u16(bytes, header + 26))
        let extraLength = Int(u16(bytes, header + 28))
        let start = header + 30 + nameLength + extraLength
        guard start + entry.compressedSize <= bytes.count else { throw SpreadsheetError.unreadable }
        let compressed = bytes[start..<(start + entry.compressedSize)]

        switch entry.method {
        case 0:
            return Data(compressed)
        case 8:
            return try inflate(compressed, expected: entry.uncompressedSize)
        default:
            throw SpreadsheetError.unreadable
        }
    }

    private static func readEntries(_ bytes: [UInt8]) throws -> [ZipEntry] {
        guard let eocd = findEOCD(bytes) else { throw SpreadsheetError.unreadable }
        let count = Int(u16(bytes, eocd + 10))
        var cursor = Int(u32(bytes, eocd + 16))
        var result: [ZipEntry] = []

        for _ in 0..<count {
            guard cursor + 46 <= bytes.count,
                  bytes[cursor] == 0x50, bytes[cursor + 1] == 0x4b,
                  bytes[cursor + 2] == 0x01, bytes[cursor + 3] == 0x02 else {
                throw SpreadsheetError.unreadable
            }
            let method = u16(bytes, cursor + 10)
            let compressedSize = Int(u32(bytes, cursor + 20))
            let uncompressedSize = Int(u32(bytes, cursor + 24))
            let nameLength = Int(u16(bytes, cursor + 28))
            let extraLength = Int(u16(bytes, cursor + 30))
            let commentLength = Int(u16(bytes, cursor + 32))
            let localOffset = Int(u32(bytes, cursor + 42))
            let nameStart = cursor + 46
            guard nameStart + nameLength <= bytes.count else { throw SpreadsheetError.unreadable }
            let name = String(decoding: bytes[nameStart..<(nameStart + nameLength)], as: UTF8.self)
            result.append(
                ZipEntry(
                    name: name,
                    method: method,
                    compressedSize: compressedSize,
                    uncompressedSize: uncompressedSize,
                    localHeaderOffset: localOffset
                )
            )
            cursor = nameStart + nameLength + extraLength + commentLength
        }
        return result
    }

    private static func findEOCD(_ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 22 else { return nil }
        var index = bytes.count - 22
        let lower = max(0, bytes.count - 22 - 65535)
        while index >= lower {
            if bytes[index] == 0x50, bytes[index + 1] == 0x4b,
               bytes[index + 2] == 0x05, bytes[index + 3] == 0x06 {
                return index
            }
            index -= 1
        }
        return nil
    }

    private func inflate(_ source: ArraySlice<UInt8>, expected: Int) throws -> Data {
        guard expected > 0 else { return Data() }
        var destination = [UInt8](repeating: 0, count: expected)
        let written = destination.withUnsafeMutableBytes { dst -> Int in
            source.withUnsafeBytes { src -> Int in
                guard let dstBase = dst.baseAddress, let srcBase = src.baseAddress else { return 0 }
                return compression_decode_buffer(
                    dstBase.assumingMemoryBound(to: UInt8.self),
                    expected,
                    srcBase.assumingMemoryBound(to: UInt8.self),
                    source.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard written > 0 else { throw SpreadsheetError.unreadable }
        return Data(destination.prefix(written))
    }
}

private func u16(_ bytes: [UInt8], _ index: Int) -> UInt16 {
    UInt16(bytes[index]) | (UInt16(bytes[index + 1]) << 8)
}

private func u32(_ bytes: [UInt8], _ index: Int) -> UInt32 {
    UInt32(bytes[index]) | (UInt32(bytes[index + 1]) << 8)
        | (UInt32(bytes[index + 2]) << 16) | (UInt32(bytes[index + 3]) << 24)
}

// MARK: - sharedStrings.xml

private final class SharedStringsParser: NSObject, XMLParserDelegate {
    private var strings: [String] = []
    private var current = ""
    private var inString = false
    private var inText = false

    static func parse(data: Data) -> [String] {
        let parser = XMLParser(data: data)
        let delegate = SharedStringsParser()
        parser.delegate = delegate
        parser.parse()
        return delegate.strings
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "si":
            inString = true
            current = ""
        case "t":
            inText = true
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inString, inText else { return }
        current += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        switch elementName {
        case "t":
            inText = false
        case "si":
            strings.append(current)
            current = ""
            inString = false
        default:
            break
        }
    }
}

// MARK: - sheet1.xml

private final class SheetParser: NSObject, XMLParserDelegate {
    struct Result {
        var rows: [[String]]
        var merges: [CellMerge]
    }

    private let sharedStrings: [String]
    private var cells: [Int: [Int: String]] = [:]
    private var merges: [CellMerge] = []

    private var currentRow = 0
    private var currentColumn = 0
    private var currentType = ""
    private var valueBuffer = ""
    private var inlineBuffer = ""
    private var inValue = false
    private var inInlineText = false

    static func parse(data: Data, sharedStrings: [String]) throws -> Result {
        let parser = XMLParser(data: data)
        let delegate = SheetParser(sharedStrings: sharedStrings)
        parser.delegate = delegate
        guard parser.parse() else { throw SpreadsheetError.unreadable }
        return delegate.result()
    }

    init(sharedStrings: [String]) {
        self.sharedStrings = sharedStrings
    }

    private func result() -> Result {
        guard let maxRow = cells.keys.max(), let maxCol = cells.values.flatMap({ $0.keys }).max() else {
            return Result(rows: [], merges: merges)
        }
        var rows: [[String]] = []
        for row in 0...maxRow {
            var line = Array(repeating: "", count: maxCol + 1)
            if let values = cells[row] {
                for (col, text) in values where col <= maxCol {
                    line[col] = text
                }
            }
            rows.append(line)
        }
        return Result(rows: rows, merges: merges)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "c":
            currentType = attributeDict["t"] ?? ""
            valueBuffer = ""
            inlineBuffer = ""
            if let ref = attributeDict["r"] {
                let position = SheetParser.position(of: ref)
                currentRow = position.row
                currentColumn = position.col
            } else {
                currentColumn += 1
            }
        case "v":
            inValue = true
            valueBuffer = ""
        case "is":
            inlineBuffer = ""
        case "t":
            if currentType == "inlineStr" {
                inInlineText = true
            }
        case "mergeCell":
            if let ref = attributeDict["ref"] {
                parseMerge(ref)
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inValue {
            valueBuffer += string
        }
        if inInlineText {
            inlineBuffer += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        switch elementName {
        case "v":
            inValue = false
        case "t":
            inInlineText = false
        case "c":
            let text = resolvedText()
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                cells[currentRow, default: [:]][currentColumn] = trimmed
            }
        default:
            break
        }
    }

    private func resolvedText() -> String {
        switch currentType {
        case "s":
            if let index = Int(valueBuffer.trimmingCharacters(in: .whitespaces)),
               index >= 0, index < sharedStrings.count {
                return sharedStrings[index]
            }
            return ""
        case "inlineStr":
            return inlineBuffer
        case "str":
            return valueBuffer
        default:
            return Self.displayNumeric(valueBuffer)
        }
    }

    private static func displayNumeric(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard let value = Double(trimmed) else { return trimmed }
        // Excel 里的时间是没有日期的小数：0.3333 = 08:00
        if value > 0, value < 1 {
            let minutes = Int((value * 1440).rounded())
            return String(format: "%d:%02d", minutes / 60, minutes % 60)
        }
        if value == value.rounded(), abs(value) < 1_000_000 {
            return String(Int(value))
        }
        return trimmed
    }

    private func parseMerge(_ ref: String) {
        let parts = ref.split(separator: ":")
        guard parts.count == 2 else { return }
        let start = Self.position(of: String(parts[0]))
        let end = Self.position(of: String(parts[1]))
        merges.append(
            CellMerge(
                row: start.row,
                col: start.col,
                rowSpan: max(1, end.row - start.row + 1),
                colSpan: max(1, end.col - start.col + 1)
            )
        )
    }

    static func position(of ref: String) -> (row: Int, col: Int) {
        var col = 0
        var row = 0
        var seenDigit = false
        for scalar in ref.uppercased().unicodeScalars {
            if CharacterSet.uppercaseLetters.contains(scalar) {
                col = col * 26 + Int(scalar.value) - 64
            } else if CharacterSet.decimalDigits.contains(scalar) {
                seenDigit = true
                row = row * 10 + Int(scalar.value) - 48
            }
        }
        return (max(0, row - 1), max(0, col - 1))
    }
}
