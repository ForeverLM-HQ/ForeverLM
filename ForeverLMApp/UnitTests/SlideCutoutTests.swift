import CoreGraphics
import Testing
@testable import ForeverLM

#if os(macOS)

@Suite("Slide cutout")
struct SlideCutoutTests {
    /// A dark 1600 × 900 room with a slide at `corners` (pixels from the top left), its
    /// left half red and its right half blue.
    private static func room(_ corners: [CGPoint]) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: 1600, height: 900, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.translateBy(x: 0, y: 900)
        context.scaleBy(x: 1, y: -1)
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        let top = middle(corners[0], corners[1]), bottom = middle(corners[3], corners[2])
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.addLines(between: [corners[0], top, bottom, corners[3]])
        context.fillPath()
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.addLines(between: [top, corners[1], corners[2], bottom])
        context.fillPath()
        return try #require(context.makeImage())
    }

    private static func color(of image: CGImage, x: Double, y: Double) throws -> [UInt8] {
        let context = try #require(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let width = Double(image.width), height = Double(image.height)
        context.draw(image, in: CGRect(x: -x * width, y: -(1 - y) * height, width: width, height: height))
        let pixel = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return [pixel[0], pixel[1], pixel[2]]
    }

    @Test("A slide seen from the side comes out straight, whole and in a slide's shape", arguments: [
        [CGPoint(x: 91, y: 92), CGPoint(x: 1010, y: 50), CGPoint(x: 1004, y: 702), CGPoint(x: 82, y: 669)],
        [CGPoint(x: 281, y: 116), CGPoint(x: 916, y: 145), CGPoint(x: 929, y: 490), CGPoint(x: 299, y: 552)],
    ])
    func keystone(corners: [CGPoint]) throws {
        let part = corners.map { CGPoint(x: $0.x / 1600, y: $0.y / 900) }
        let slide = try #require(SlideCutout.cut(try Self.room(corners), to: .init(topLeft: part[0], topRight: part[1], bottomRight: part[2], bottomLeft: part[3])))
        #expect(abs(Double(slide.width) / Double(slide.height) - 16.0 / 9) < 0.01)
        for y in [0.03, 0.5, 0.97] {
            let left = try Self.color(of: slide, x: 0.03, y: y), right = try Self.color(of: slide, x: 0.97, y: y)
            #expect(left[0] > 180 && left[2] < 80)
            #expect(right[2] > 180 && right[0] < 80)
        }
    }

    @Test("A slide beside a webcam keeps its own pixels")
    func straight() throws {
        let slide = try #require(SlideCutout.cut(
            try Self.room([CGPoint(x: 0, y: 0), CGPoint(x: 1200, y: 0), CGPoint(x: 1200, y: 900), CGPoint(x: 0, y: 900)]),
            to: .init(topLeft: .zero, topRight: CGPoint(x: 0.75, y: 0), bottomRight: CGPoint(x: 0.75, y: 1), bottomLeft: CGPoint(x: 0, y: 1))
        ))
        #expect(slide.width == 1200 && slide.height == 900)
    }
}

#endif
