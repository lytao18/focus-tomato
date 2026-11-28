import XCTest
import AppKit
import Vision
@testable import FocusCore

/// 端到端验证：画一张课表 → Vision OCR → TimetableParser 重建网格
final class TimetableOCRIntegrationTests: XCTestCase {

    private func makeTimetableImage() -> CGImage {
        let width = 1200
        let height = 800
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()

        let headerFont = NSFont.systemFont(ofSize: 24, weight: .semibold)
        let cellFont = NSFont.systemFont(ofSize: 20)
        let attr: [NSAttributedString.Key: Any] = [
            .font: cellFont,
            .foregroundColor: NSColor.black
        ]
        let headerAttr: [NSAttributedString.Key: Any] = [
            .font: headerFont,
            .foregroundColor: NSColor.black
        ]

        let weekdays = ["周一", "周二", "周三"]
        for (index, name) in weekdays.enumerated() {
            (name as NSString).draw(
                at: NSPoint(x: 220 + index * 220, y: 700),
                withAttributes: headerAttr
            )
        }

        ("08:00-08:45" as NSString).draw(at: NSPoint(x: 20, y: 610), withAttributes: attr)
        ("08:55-09:40" as NSString).draw(at: NSPoint(x: 20, y: 505), withAttributes: attr)

        ("高等数学\nA101" as NSString).draw(at: NSPoint(x: 220, y: 590), withAttributes: attr)
        ("线性代数\n张三" as NSString).draw(at: NSPoint(x: 440, y: 590), withAttributes: attr)
        ("大学物理\nB203" as NSString).draw(at: NSPoint(x: 220, y: 485), withAttributes: attr)

        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage!
    }

    private func ocr(_ image: CGImage) throws -> [TextBlock] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = true
        request.minimumTextHeight = 0.008

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            return TextBlock(
                text: candidate.string,
                x: Double(box.minX),
                y: Double(1 - box.maxY),
                width: Double(box.width),
                height: Double(box.height)
            )
        }
    }

    func testSyntheticTimetablePipeline() throws {
        let image = makeTimetableImage()
        let blocks = try ocr(image)

        XCTAssertFalse(blocks.isEmpty, "OCR 应该识别出文字")

        let result = TimetableParser.parse(blocks: blocks)
        dump(result.courses)

        XCTAssertGreaterThanOrEqual(result.courses.count, 2, "至少应解析出 2 门课，实际识别块：\(blocks.map(\.text))")

        let math = result.courses.first { $0.name.contains("高等数学") }
        XCTAssertNotNil(math)
        XCTAssertEqual(math?.weekday, 1)
        XCTAssertEqual(math?.periodStart, 1)
        XCTAssertEqual(math?.startMinutes, 8 * 60)
        XCTAssertEqual(math?.location, "A101")

        let physics = result.courses.first { $0.name.contains("大学物理") }
        XCTAssertNotNil(physics)
        XCTAssertEqual(physics?.periodStart, 2)
        XCTAssertEqual(physics?.startMinutes, 8 * 60 + 55)
    }

    private func dump(_ courses: [ParsedCourseDraft]) {
        for course in courses {
            print("解析：\(course.weekday) 周\(course.periodStart)-\(course.periodEnd) 节 \(course.name) @\(course.location) 教师:\(course.teacher) 时间:\(course.startMinutes ?? -1)-\(course.endMinutes ?? -1)")
        }
    }
}
