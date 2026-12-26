import CoreGraphics
import CoreText
import Foundation
import Testing
import Vision

// What some tests need from the machine or the checkout. A test that names one
// is skipped, with the reason in the results, where it is missing.

/// The vectors the website's own tests run too. The website is kept in another
/// repository, so a checkout of this one alone does not have them.
enum SharedVectors {
    static let missing: Comment = "The website's shared test vectors are not in this checkout"

    static func url(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // Support
            .deletingLastPathComponent()   // UnitTests
            .deletingLastPathComponent()   // ForeverLMApp
            .deletingLastPathComponent()
            .appendingPathComponent("docs-site/website/test/\(name)")
    }

    static func exist(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: url(name).path)
    }
}

/// Whether the system reads print at all here: a virtual Mac can answer every
/// picture with no words. It asks Vision itself, not ForeverLM's reader, so a
/// fault in the reader still fails its tests.
enum TextRecognition {
    static let missing: Comment = "The system's text recognition reads no words on this Mac"

    static let works: Bool = {
        guard let context = CGContext(
            data: nil, width: 1_000, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return false }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1_000, height: 300))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Reading printed words", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 64, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ]))
        context.textPosition = CGPoint(x: 90, y: 120)
        CTLineDraw(line, context)
        guard let image = context.makeImage() else { return false }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            return false
        }
        return (request.results ?? []).contains { observation in
            observation.topCandidates(1).first?.string.lowercased().contains("printed") ?? false
        }
    }()
}
