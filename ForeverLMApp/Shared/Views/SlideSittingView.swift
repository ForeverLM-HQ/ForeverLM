import SwiftUI

/// A memory session's slides: everything due to be explained, one story or page of slides after
/// another, each with its own schedule and record (`SlideReviewView`). Start Review deals them before
/// the cards that are left.
struct SlideSittingView: View {
    /// What one stop needs, read as the sitting comes to it.
    struct Review {
        let map: ConceptStoryMap
        let pictures: SlideReviewPictures
        let items: [SlideReview.Item]
        /// Whose choice of detail it keeps (`ConceptStoryPlace`).
        let placeID: String
        let host: SlideReviewHost
        /// Closes the page its small pictures are drawn on.
        var close: @MainActor () -> Void = {}

        @MainActor
        static func story(_ site: ConceptStorySite, items: [SlideReview.Item], host: SlideReviewHost) -> Review {
            let pictures = site.pictures()
            return Review(map: site.map, pictures: .story(site, pictures), items: items, placeID: site.cardID, host: host, close: { pictures.close() })
        }
    }

    struct Stop {
        let count: Int
        /// Nil where it could not be read: the sitting goes on without it, and it stays due.
        let read: @MainActor () async -> Review?
    }

    /// Dealt once: what is graded on the way does not change them.
    @State var stops: [Stop]
    /// Whether today's cards follow the slides.
    let cardsFollow: Bool
    /// The learner did something: a key, a send. It is what the day's minutes count.
    var onActivity: () -> Void = {}
    /// Leaves the sitting; true to go on to the cards.
    let end: (_ toCards: Bool) -> Void

    @State private var index = 0
    @State private var review: Review?
    /// How many could be read, so a sitting in which nothing could says so.
    @State private var shown = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let review {
                SlideReviewView(
                    map: review.map, pictures: review.pictures, items: review.items,
                    depth: ConceptStoryPlace.held(for: review.placeID).depth ?? 0, host: review.host,
                    onward: onward, onActivity: onActivity,
                    onDepth: { ConceptStoryPlace.keepDepth($0, for: review.placeID) }
                ) { _ in end(false) }
                    .id(index)
            } else if index < stops.count {
                ProgressView().controlSize(.large)
            } else {
                VStack(spacing: 16) {
                    Text("These slides could not be read. They stay due.")
                    Button("Close") { end(false) }.keyboardShortcut(.cancelAction)
                }
                .padding()
            }
        }
        .environment(\.colorScheme, .dark)
        .task(id: index) { await read() }
        .onDisappear { review?.close() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("slide.sitting")
    }

    private var onward: SlideReviewView.Onward? {
        let left = stops.dropFirst(index + 1).reduce(0) { $0 + $1.count }
        if index + 1 < stops.count { return .init(left: left, title: "Next Slides") { goOn() } }
        return cardsFollow ? .init(left: 0, title: "Go On to Cards") { end(true) } : nil
    }

    private func goOn() {
        review?.close()
        review = nil
        index += 1
    }

    private func read() async {
        guard index < stops.count else { return }
        let read = await stops[index].read()
        guard !Task.isCancelled else { return }
        if let read, !read.items.isEmpty {
            shown += 1
            review = read
        } else if index + 1 < stops.count || shown == 0 {
            goOn()
            if index >= stops.count, cardsFollow { end(true) }
        } else {
            end(cardsFollow)
        }
    }
}
