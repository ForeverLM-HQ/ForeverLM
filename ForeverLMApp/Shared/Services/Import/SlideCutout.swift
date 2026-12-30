import CoreGraphics
import CoreImage
import Foundation

/// The slide inside a frame of a filmed talk: where it is, and the frame cut to it.
enum SlideCutout {
    /// The slide's corners as fractions of the frame, from its top left.
    struct Quad: Codable, Equatable, Sendable {
        var topLeft: CGPoint
        var topRight: CGPoint
        var bottomRight: CGPoint
        var bottomLeft: CGPoint
    }

    enum Verdict: Equatable, Sendable {
        /// The frame is the slide.
        case whole
        case cut(Quad)
        /// People, a room, an end screen.
        case notSlide
    }

    /// Whether `judge` may decide by itself. Until it is good enough on talks it has not
    /// seen, frames stay whole and only someone looking at them cuts them
    /// (`StudioViewModel.cutSlides(of:as:)`).
    static let isAutomatic = false

    /// What each frame of one deck shows.
    static func judge(count: Int, frame: (Int) -> CGImage?) -> [Verdict] {
        Array(repeating: .whole, count: count)
    }

    private static let renderer = CIContext(options: [.cacheIntermediates: false])

    /// The slide alone, squared up. Nil when `quad` holds nothing to cut.
    static func cut(_ image: CGImage, to quad: Quad) -> CGImage? {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let corners = [quad.topLeft, quad.topRight, quad.bottomRight, quad.bottomLeft].map {
            CGPoint(x: min(max($0.x, 0), 1) * width, y: min(max($0.y, 0), 1) * height)
        }
        // A slide on a screen share stands straight: its own pixels are the best there are.
        let straight = [
            corners[0].y - corners[1].y, corners[3].y - corners[2].y, corners[0].x - corners[3].x, corners[1].x - corners[2].x,
        ].allSatisfy { abs($0) <= 2 }
        if straight {
            let part = CGRect(
                x: max(corners[0].x, corners[3].x), y: max(corners[0].y, corners[1].y),
                width: min(corners[1].x, corners[2].x) - max(corners[0].x, corners[3].x),
                height: min(corners[2].y, corners[3].y) - max(corners[0].y, corners[1].y)
            ).integral
            return part.width >= 16 && part.height >= 16 ? image.cropping(to: part) : nil
        }

        func length(_ a: Int, _ b: Int) -> CGFloat { hypot(corners[a].x - corners[b].x, corners[a].y - corners[b].y) }
        let across = max(length(0, 1), length(3, 2)), down = max(length(0, 3), length(1, 2))
        guard across >= 16, down >= 16 else { return nil }
        // Seen from the side a screen looks narrower than it is, so what comes out is
        // given the shape slides are made in.
        let seen = (length(0, 1) + length(3, 2)) / (length(0, 3) + length(1, 2))
        let shape: CGFloat = switch seen {
        case 1.2..<1.45: 4.0 / 3
        case 1.45..<2: 16.0 / 9
        default: seen
        }
        let size = CGSize(width: across.rounded(), height: (across / shape).rounded())

        let flipped = corners.map { CIVector(x: $0.x, y: height - $0.y) }
        let slide = CIImage(cgImage: image).applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": flipped[0], "inputTopRight": flipped[1], "inputBottomRight": flipped[2], "inputBottomLeft": flipped[3],
        ])
        guard !slide.extent.isEmpty, !slide.extent.isInfinite, let squared = renderer.createCGImage(slide, from: slide.extent),
              let context = CGContext(
                  data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else { return nil }
        context.interpolationQuality = .high
        context.draw(squared, in: CGRect(origin: .zero, size: size))
        return context.makeImage()
    }
}
