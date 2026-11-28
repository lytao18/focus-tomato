import Foundation
import Vision
import CoreGraphics
import FocusCore

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// 课表截图 OCR：把图片识别成带位置的文字块，交给 FocusCore 的解析器重建网格
enum TimetableOCRService {

    enum OCRError: LocalizedError {
        case invalidImage
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .invalidImage: return "图片无法解析，换一张试试。"
            case .failed(let message): return "识别失败：\(message)"
            }
        }
    }

    static func cgImage(from data: Data) -> CGImage? {
        #if os(macOS)
        guard let image = NSImage(data: data) else { return nil }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        guard let image = UIImage(data: data) else { return nil }
        return image.cgImage
        #endif
    }

    static func recognizeText(data: Data) throws -> [TextBlock] {
        guard let image = cgImage(from: data) else { throw OCRError.invalidImage }
        return try recognizeText(cgImage: image)
    }

    static func recognizeText(cgImage: CGImage) throws -> [TextBlock] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = true
        request.minimumTextHeight = 0.008

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw OCRError.failed(error.localizedDescription)
        }

        let observations = request.results ?? []
        return observations.compactMap { observation in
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
}
