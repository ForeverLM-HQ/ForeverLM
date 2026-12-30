import Foundation

#if os(macOS)
import AppKit
import ImageIO
#else
import UIKit
#endif

/// Persistent disk cache for source thumbnails (books, papers, articles, podcasts).
/// Thumbnails are tiny JPEGs (~2-10 KB each) stored in ~/Library/Caches/Thumbnails/.
/// Not synced to iCloud — purely a local performance cache.
final class ThumbnailDiskCache: @unchecked Sendable {
    static let shared = ThumbnailDiskCache()

    #if os(macOS)
    /// The photographs of a Canvas's slides, whole and small
    /// (`KnowledgeMapFigurePictures`), apart from the thumbnails: a canvas of
    /// thousands of slides needs far more room than those, and in one folder
    /// each launch threw most of them out, to be photographed again one by one
    /// while their cards showed only a title.
    static let slides = ThumbnailDiskCache(folder: "SlidePictures", diskBudget: 2048 * 1024 * 1024)
    static let smallSlides = ThumbnailDiskCache(folder: "SlidePicturesSmall", diskBudget: 512 * 1024 * 1024)
    #endif

    private let cacheDirectory: URL
    private let diskBudget: Int64

    /// All encoding and file writes happen on this queue so callers (often the
    /// main actor) never block on JPEG encoding or disk I/O.
    private let ioQueue = DispatchQueue(label: "com.foreverlm.thumbnail-disk-cache", qos: .utility)

    /// Individually these files are nothing, but a library that keeps gaining
    /// sources keeps gaining thumbnails, and without a cap none would ever go. Half a
    /// year, capped at 250 MB, outlasts any thumbnail a reader still scrolls
    /// past; anything evicted is re-fetched the next time its row is drawn.
    private static let thumbnailBudget: Int64 = 250 * 1024 * 1024
    private static let lifetime: TimeInterval = 180 * MemoryTutorScheduler.secondsPerDay

    /// Read and written only on `ioQueue`, which is what keeps the sweep to one
    /// per launch without a lock.
    private var hasSwept = false

    private init(folder: String = "Thumbnails", diskBudget: Int64 = ThumbnailDiskCache.thumbnailBudget) {
        let base = FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask).first!
        cacheDirectory = base.appendingPathComponent(folder, isDirectory: true)
        self.diskBudget = diskBudget
    }

    /// Test-only initializer that uses a custom cache directory.
    init(cacheDirectory: URL) {
        self.cacheDirectory = cacheDirectory
        diskBudget = Self.thumbnailBudget
    }

    func cacheFileURL(for key: String) -> URL {
        let hash = key.sha256Hex
        return cacheDirectory.appendingPathComponent(hash + ".jpg")
    }

    /// Whether a thumbnail is kept for `key`. One look at the disk.
    func holds(_ key: String) -> Bool {
        FileManager.default.fileExists(atPath: cacheFileURL(for: key).path)
    }

    /// Read a cached thumbnail from disk, off the main actor. On the Mac its
    /// pixels are read here too: an `NSImage` made from a file reads them when it
    /// is first drawn, on the main thread, while its row is scrolled into sight.
    func cachedImage(for key: String) -> PlatformImage? {
        let fileURL = cacheFileURL(for: key)
        #if os(macOS)
        return Self.decoded(CGImageSourceCreateWithURL(fileURL as CFURL, nil))
        #else
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        return PlatformImage(contentsOfFile: fileURL.path)
        #endif
    }

    #if os(macOS)
    /// A picture with its pixels already read; nil when it is none.
    static func decoded(_ data: Data) -> NSImage? {
        decoded(CGImageSourceCreateWithData(data as CFData, nil))
    }

    private static func decoded(_ source: CGImageSource?) -> NSImage? {
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let source, let image = CGImageSourceCreateImageAtIndex(source, 0, options) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
    #endif

    /// Write a thumbnail image to disk as JPEG. Fire-and-forget: encoding and
    /// the write run on a background queue, never on the caller's thread.
    func store(_ image: PlatformImage, for key: String) {
        // Take an immutable snapshot here, on the caller's own thread, instead
        // of handing the image itself to `ioQueue`. Callers store the same
        // instance in `ImageCache` and hand it straight to SwiftUI, so reading
        // it from a utility-QoS queue makes the main thread block on NSImage's
        // internal representation lock behind background work — the priority
        // inversion the Thread Performance Checker flags. A CGImage is
        // immutable and shares no lock with the image the UI is drawing.
        guard let snapshot = Self.snapshot(of: image) else { return }
        ioQueue.async {
            guard let data = Self.jpegData(from: snapshot) else { return }
            self.write(data, for: key)
        }
    }

    /// Writes a file already encoded, and returns once it is on disk.
    func store(jpeg data: Data, for key: String) async {
        await withCheckedContinuation { continuation in
            ioQueue.async {
                self.write(data, for: key)
                continuation.resume()
            }
        }
    }

    /// Only on `ioQueue`.
    private func write(_ data: Data, for key: String) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: cacheDirectory.path) {
            try? fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        }
        if !hasSwept {
            hasSwept = true
            CacheDirectorySweep.sweep(
                directory: cacheDirectory,
                maximumBytes: diskBudget,
                maximumAge: Self.lifetime
            )
        }
        try? data.write(to: cacheFileURL(for: key), options: .atomic)
    }

    private static func snapshot(of image: PlatformImage) -> CGImage? {
        #if os(macOS)
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        #else
        return image.cgImage
        #endif
    }

    private static func jpegData(from image: CGImage) -> Data? {
        #if os(macOS)
        let rep = NSBitmapImageRep(cgImage: image)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
        #else
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.85)
        #endif
    }
}
