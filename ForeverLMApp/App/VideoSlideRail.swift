import SwiftUI

/// A talk's slides in a column beside its playing video: the one on screen is marked
/// and kept in view, and a click on another plays the talk from there (product owner,
/// 2026-12-30: "use the nicely extracted slides besides the video for navigation").
struct VideoSlideRail: View {
    let slides: [YouTubeSlideFrameContext]
    /// Read here alone, so a tick of the player redraws nothing else.
    let playhead: TranscriptPlayhead
    let playFrom: (Double) -> Void
    /// Opens the slides large at one of them.
    let browse: (YouTubeSlideFrameContext) -> Void
    /// Reads one of them for the papers it cites; nil while another is read.
    var findPapers: ((YouTubeSlideFrameContext) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentID: Int?
    /// While the pointer is over the column it stays where the learner scrolled it.
    @State private var isPointerInside = false

    static let thumbWidth: CGFloat = 144
    static let width = thumbWidth + 2 * StudioDesign.Spacing.small

    /// Whether the column fits beside a video `paneWidth` wide and leaves it at least
    /// `minVideo`. One slide is nothing to move between.
    static func fits(slideCount: Int, paneWidth: CGFloat, minVideo: CGFloat) -> Bool {
        slideCount >= 2 && paneWidth - width >= minVideo
    }

    /// The slide the video stands on; nil before it has played.
    static func current(at seconds: Double?, in slides: [YouTubeSlideFrameContext]) -> Int? {
        guard let seconds, seconds.isFinite, let first = slides.compactMap(\.timeSeconds).min(), seconds >= first else { return nil }
        return slides[safe: SlideDeckPosition.index(at: seconds, in: slides)]?.id
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: StudioDesign.Spacing.small) {
                    ForEach(Array(slides.enumerated()), id: \.element.id) { offset, slide in
                        thumb(slide, number: offset + 1)
                    }
                }
                .padding(StudioDesign.Spacing.small)
            }
            .background {
                TranscriptPlayheadTicker(playhead: playhead) { mark(at: $0) }
            }
            .onAppear {
                mark(at: playhead.time)
                if let currentID { proxy.scrollTo(currentID, anchor: .center) }
            }
            .onChange(of: slides.map(\.id)) { _, _ in mark(at: playhead.time) }
            .onChange(of: currentID) { _, current in
                guard let current, !isPointerInside else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    proxy.scrollTo(current, anchor: .center)
                }
            }
        }
        .frame(width: Self.width)
        .background(Color(nsColor: .textBackgroundColor), ignoresSafeAreaEdges: [])
        .onHover { isPointerInside = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Slides")
        .accessibilityIdentifier("studio.reader.slideRail")
    }

    private func mark(at seconds: Double?) {
        let current = Self.current(at: seconds, in: slides)
        if current != currentID { currentID = current }
    }

    private func thumb(_ slide: YouTubeSlideFrameContext, number: Int) -> some View {
        let isCurrent = slide.id == currentID
        return Button {
            guard let seconds = slide.timeSeconds else { return }
            currentID = slide.id
            playFrom(seconds)
        } label: {
            SlideDeckImage(slide: slide, maxPixel: 2 * Self.thumbWidth)
                .frame(width: Self.thumbWidth, height: Self.thumbWidth * 9 / 16)
                .slideThumbMark(isCurrent: isCurrent)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(slide.timeSeconds == nil)
        .help(slide.timeSeconds.map { "Play from \(YouTubeTranscriptTime.display($0))" } ?? "")
        .contextMenu {
            Button("Browse Slides from Here") { browse(slide) }
            Button("Find Papers on This Slide") { findPapers?(slide) }
                .disabled(findPapers == nil)
        }
        .accessibilityLabel("Slide \(number) of \(slides.count)")
        .accessibilityValue(slide.timeSeconds.map(YouTubeTranscriptTime.display) ?? "")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

extension View {
    /// A small slide in a column, a strip or a deck's list. The current one has a thick ring in the accent
    /// colour around it, a gap apart, so it shows on white, dark and blue slides alike
    /// (product owner, 2026-12-31: "make it clearer in the carousel which slide is selected").
    /// The ring takes 5 of the 8 points between two slides and moves nothing.
    func slideThumbMark(isCurrent: Bool) -> some View {
        clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
            }
            .overlay {
                if isCurrent {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 3)
                        .padding(-5)
                }
            }
    }
}
