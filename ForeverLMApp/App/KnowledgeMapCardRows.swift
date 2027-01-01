import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: - The rows that offer cards for the canvas
//
// docs/knowledge-map-design.md, "Adding to the canvas (2026-10-10)". What the
// add box and the find field's list draw: a card as what it is, dragged whole.
// The sidebar that listed the same rows beside the plane is gone (product
// owner, 2026-12-27).

// MARK: What a row looks like

/// A card drawn as what it is (the add box's and the find field's results):
/// an Idea a small yellow note, a clip its picture, a source its kind's glyph in its type's tint with its byline, any other card
/// its glyph and title.
struct KnowledgeMapCardRowLabel: View {
    @Environment(\.colorScheme) private var colorScheme

    let node: KnowledgeMapNode
    let map: KnowledgeMapModel

    private static let stickyFill = (light: "#fff3b0", dark: "#5c4f1c")
    private static let stickyInk = (light: "#3d3200", dark: "#fff6d6")

    var body: some View {
        switch node.kind {
        case "idea": note
        case "clip": clip
        case "source": titled(subtitle: node.sub)
        default: titled(subtitle: nil)
        }
    }

    /// An Idea: its title and two lines of its note, on the plane's yellow.
    private var note: some View {
        let dark = colorScheme == .dark
        return VStack(alignment: .leading, spacing: 3) {
            Text(node.title)
                .zoomedSystemFont(size: 12, weight: .medium)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if node.sub != KnowledgeMapAddSearch.noteLessIdeaLine, !node.sub.isEmpty {
                Text(node.sub)
                    .zoomedSystemFont(size: 11)
                    .opacity(0.75)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Color(mapHex: dark ? Self.stickyInk.dark : Self.stickyInk.light))
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(mapHex: dark ? Self.stickyFill.dark : Self.stickyFill.light),
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
        )
    }

    /// A clip: its picture 64 points tall (a passage its words), then its
    /// title and the paper it came from.
    private var clip: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let words = node.quote, !words.isEmpty {
                Text("“\(words)”")
                    .zoomedSystemFont(size: 11.5)
                    .italic()
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 8)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(KnowledgeMapCardGlyph.tint(for: node)).frame(width: 2)
                    }
            } else {
                KnowledgeMapClipPicture(node: node, map: map)
            }
            Text(node.title)
                .zoomedSystemFont(size: 12, weight: .medium)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if !node.sub.isEmpty {
                Text(node.sub)
                    .zoomedSystemFont(size: 10.5)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A source, Page, site, chat, canvas or picture: its glyph in its tint.
    private func titled(subtitle: String?) -> some View {
        HStack(alignment: .center, spacing: 9) {
            KnowledgeMapGlyphTile(symbol: KnowledgeMapCardGlyph.symbol(for: node), tint: KnowledgeMapCardGlyph.tint(for: node))
            VStack(alignment: .leading, spacing: 1) {
                Text(node.title)
                    .zoomedSystemFont(size: 12)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .zoomedSystemFont(size: 10.5)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A slide of the canvas as the find field lists it: its picture, its title,
/// the line that holds what was typed, and the region it stands in, since the
/// same slide is often in several talks.
struct KnowledgeMapSlideRowLabel: View {
    let node: KnowledgeMapNode
    let map: KnowledgeMapModel
    let query: String

    @State private var picture: NSImage?

    var body: some View {
        // The words are not observed; their revision is.
        let _ = map.slideWordsRevision
        HStack(alignment: .top, spacing: 9) {
            Color.primary.opacity(0.06)
                .overlay {
                    if let picture { Image(nsImage: picture).resizable().scaledToFill() }
                }
                .frame(width: 96, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(node.title)
                    .zoomedSystemFont(size: 12, weight: .medium)
                    .lineLimit(1)
                if let found = map.slideWords[node.ref]?.excerpt(for: query) {
                    (Text(found.isFromNotes ? "Notes: " : "") + Text(found.before)
                        + Text(found.match).fontWeight(.semibold).foregroundColor(.primary) + Text(found.after))
                        .zoomedSystemFont(size: 11)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let region = map.namedRegion(around: node.ref) {
                    Text(region)
                        .zoomedSystemFont(size: 10.5)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .task(id: node.ref) {
            guard picture == nil, let figure = map.figureCards[node.ref] else { return }
            picture = await KnowledgeMapFigurePictures.shared.smallPicture(for: figure)
        }
    }
}

/// A notebook as a row: its book glyph, its name and how many cards it holds.
struct KnowledgeMapNotebookRowLabel: View {
    let notebook: KnowledgeMapNotebook

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            KnowledgeMapGlyphTile(symbol: "book.closed", tint: .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(notebook.title)
                    .zoomedSystemFont(size: 12)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(notebook.refs.count == 1 ? "1 card" : "\(notebook.refs.count) cards")
                    .zoomedSystemFont(size: 10.5)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A glyph on a soft square of its tint.
struct KnowledgeMapGlyphTile: View {
    let symbol: String
    let tint: Color

    var body: some View {
        Image(systemName: symbol)
            .zoomedSystemFont(size: 12, weight: .medium)
            .foregroundStyle(tint)
            .frame(width: 26, height: 26)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// A figure clip's picture, 64 points tall, drawn from its page region by
/// `KnowledgeMapModel.clipPicture`; a photo glyph stands in until it comes.
private struct KnowledgeMapClipPicture: View {
    let node: KnowledgeMapNode
    let map: KnowledgeMapModel

    @State private var picture: NSImage?

    var body: some View {
        Group {
            if let picture {
                Image(nsImage: picture)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
            } else {
                Image(systemName: "photo")
                    .zoomedSystemFont(size: 16)
                    .foregroundStyle(.tertiary)
                    .frame(width: 100, height: 64)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: node.ref) {
            guard picture == nil, let clipID = KnowledgeMap.ItemRef(node.ref)?.id, let clip = map.clips[clipID],
                  let draw = map.clipPicture else { return }
            picture = await KnowledgeMapRowPictures.shared.picture(for: node.ref, clip: clip, draw: draw)
        }
    }
}

/// The clips' pictures the rows have drawn, kept by ref so a row that scrolls
/// back into view, or the same clip in the add box, does not draw it again.
@MainActor
final class KnowledgeMapRowPictures {
    static let shared = KnowledgeMapRowPictures()

    private var images: [String: NSImage] = [:]
    /// Rows are small, so a few dozen are enough; past this the cache starts over.
    private static let capacity = 120

    func picture(
        for ref: String,
        clip: SourceHighlight,
        draw: @MainActor (SourceHighlight) async -> String?
    ) async -> NSImage? {
        if let cached = images[ref] { return cached }
        guard let dataURL = await draw(clip) else { return nil }
        // The bytes are decoded to row size off the main actor.
        let thumbnail = await Task.detached(priority: .utility) { Self.thumbnail(fromDataURL: dataURL) }.value
        guard let thumbnail else { return nil }
        let image = NSImage(cgImage: thumbnail, size: NSSize(width: thumbnail.width, height: thumbnail.height))
        if images.count >= Self.capacity { images.removeAll() }
        images[ref] = image
        return image
    }

    /// A data URL's picture, at most 256 pixels along its long side: twice a
    /// row's height, for a sharp picture on a Retina display.
    nonisolated private static func thumbnail(fromDataURL url: String) -> CGImage? {
        guard let comma = url.firstIndex(of: ","),
              let data = Data(base64Encoded: String(url[url.index(after: comma)...])),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 256,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// A card's glyph and tint: the type's own, as the renderer draws its dot
/// (`TYPE_TINTS`).
enum KnowledgeMapCardGlyph {
    static func symbol(for node: KnowledgeMapNode) -> String {
        switch node.kind {
        case "source":
            return StudioSourceType(rawValue: node.type)?.symbolName ?? "doc.richtext"
        case "doc":
            switch node.type {
            case "site": return "globe"
            case "animation": return ArtifactKind.animation.symbolName
            case "audio": return ArtifactKind.audioOverview.symbolName
            case "reading": return ArtifactKind.mnemonicReading.symbolName
            default: return "doc.text"
            }
        case "chat": return "bubble.left.and.bubble.right"
        case "canvas": return KnowledgeMap.symbolName
        case "picture", "clip": return "photo"
        case "figure": return "chart.bar.xaxis"
        case "slide": return Slide.symbolName
        case "page": return "doc.plaintext"
        default: return "doc"
        }
    }

    /// The renderer's tints by type; the kind's, then the neutral grey, when a
    /// type has none.
    private static let tints: [String: String] = [
        "paper": "#378ADD", "article": "#1D9E75", "podcast": "#7F77DD", "video": "#D85A30",
        "book": "#BA7517", "meeting": "#888780", "course": "#639922", "xPost": "#5F5E5A",
        "idea": "#EF9F27", "clip": "#D4537E", "page": "#5B6B7F",
        "doc": "#5F5E5A", "site": "#0F6E56", "animation": "#7F77DD", "audio": "#993556", "reading": "#BA7517",
        "picture": "#8E6BBF", "chat": "#5AC8FA", "canvas": "#7F77DD", "figure": "#0F6E56", "slide": "#0F6E56",
    ]
    private static let neutral = "#888780"

    static func tint(for node: KnowledgeMapNode) -> Color {
        Color(mapHex: tints[node.type] ?? tints[node.kind] ?? neutral)
    }
}

// MARK: Dragging a row

extension View {
    /// The open hand a row shows under the pointer: it can be picked up. Where
    /// the system has pointer styles (macOS 15) it owns the cursor's life, so
    /// a row that leaves while the pointer is over it (a card set down is no
    /// longer listed) never leaves a hand behind; before that, the
    /// app's own hover helper.
    @ViewBuilder
    func openHandCursor() -> some View {
        if #available(macOS 15.0, *) {
            pointerStyle(.grabIdle)
        } else {
            cursor(.openHand)
        }
    }
}

/// What a result row puts on the drag: the card itself
/// (`KnowledgeMapCardTransfer`, which the plane reads first and takes for all
/// the drag carries), and the kind's own drag besides, so an Idea, a chat or a
/// Page takes the card as it takes it from the Sources list or Pages: a
/// source's article, a Doc's artifact, a clip's clip.
@MainActor
func knowledgeMapCardDragProvider(ref: String, vm: StudioViewModel, map: KnowledgeMapModel) -> NSItemProvider {
    let provider: NSItemProvider
    switch KnowledgeMap.ItemRef(ref) {
    case .some(let item) where item.kind == .source:
        provider = vm.articles.first(where: { $0.id == item.id }).map { articleDragProvider(for: $0) } ?? NSItemProvider()
    case .some(let item) where item.kind == .doc:
        provider = vm.artifacts.first(where: { $0.id == item.id }).map { studioArtifactDragProvider(for: $0) } ?? NSItemProvider()
    case .some(let item) where item.kind == .clip:
        provider = knowledgeMapClipDragProvider(clipID: item.id, map: map) ?? NSItemProvider()
    default:
        provider = NSItemProvider()
    }
    provider.registerKnowledgeMapCards([ref])
    return provider
}

extension NSItemProvider {
    /// Puts cards on the drag by their refs (`KnowledgeMapCardTransfer`, own
    /// process only): the Canvas's plane sets down exactly these.
    func registerKnowledgeMapCards(_ refs: [String]) {
        guard let data = try? JSONEncoder().encode(KnowledgeMapCardTransfer(refs: refs)) else { return }
        registerDataRepresentation(forTypeIdentifier: UTType.knowledgeMapCard.identifier, visibility: .ownProcess) { done in
            done(data, nil)
            return nil
        }
    }
}

/// A saved clip or passage as the Reader's notes and the Canvas drag it.
@MainActor
private func knowledgeMapClipDragProvider(clipID: String, map: KnowledgeMapModel) -> NSItemProvider? {
    guard let clip = map.clips[clipID],
          let transfer = StudioClipTransfer(clip: clip) ?? StudioClipTransfer(passage: clip),
          let data = try? JSONEncoder().encode(transfer) else { return nil }
    let provider = NSItemProvider()
    provider.registerDataRepresentation(forTypeIdentifier: UTType.studioClip.identifier, visibility: .ownProcess) { done in
        done(data, nil)
        return nil
    }
    return provider
}
