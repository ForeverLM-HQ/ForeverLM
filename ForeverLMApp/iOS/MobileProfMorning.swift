import SwiftUI

/// Prof's page of today on the iPhone: the new slides, and those to explain (`ProfMorningView`).
/// The slide for a canvas is the Mac's, where canvases are arranged.
struct MobileProfMorning: View {
    let plan: () -> Void
    let chat: () -> Void
    let openLink: (URL) -> Void

    @EnvironmentObject private var vm: MobileAudioReviewViewModel
    private let store = MobileSpaceStore.shared
    @ObservedObject private var goal = MobileMemoryGoalModel.shared
    @State private var content = ProfMorningContent()
    @State private var slides: [ProfMorning.Shown] = []
    @State private var due: [SiteRecallDue] = []
    @State private var pictures = ProfMorningPictures()
    @State private var sitting: Sitting?
    /// A link opened once the slides are away.
    @State private var followed: URL?
    @State private var sittings = 0

    private struct Sitting: Identifiable {
        let id = UUID()
        let slides: [ProfMorning.Shown]
        var asked: String?
        let due: [SiteRecallDue]
    }

    var body: some View {
        ProfMorningView(day: Date(), content: content, actions: .init(
            start: { sitting = Sitting(slides: slides, due: due) },
            flip: { sitting = Sitting(slides: slides, asked: $0, due: []) },
            explain: { sitting = Sitting(slides: [], due: due) },
            plan: plan,
            chat: chat
        ))
        .task(id: "\(store.slides.count)#\(store.pages.count)#\(vm.sourcesByID.count)#\(sittings)") { await load() }
        .onAppear { goal.reload() }
        .onDisappear { pictures.close() }
        .fullScreenCover(item: $sitting) {
            sittings += 1
            if let followed { openLink(followed) }
            followed = nil
        } content: { sitting in
            ProfMorningSitting(slides: sitting.slides, asked: sitting.asked, explains: !sitting.due.isEmpty, end: { self.sitting = nil }) { shown, step in
                if let slide = store.slides[shown.slideID] {
                    MobileSlideView(slide: slide) { url in
                        followed = url
                        self.sitting = nil
                    }
                    // A swipe turns to the next new slide, as in a deck.
                    .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { drag in
                        guard abs(drag.translation.width) > 2 * abs(drag.translation.height) else { return }
                        step(drag.translation.width < 0 ? .next : .previous)
                    })
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(slide.title)
                }
            } explain: {
                SlideSittingView(stops: sitting.due.map(MobileSlideReview.stop), cardsFollow: false, onActivity: { goal.noteActivity() }) { _ in
                    self.sitting = nil
                }
                .modifier(MobileSlideSittingClock())
            }
        }
    }

    // MARK: Reading

    private func load() async {
        let now = Date(), since = ProfMorning.newSince(now)
        let added = vm.sourcesByID.mapValues(\.dateAdded)
        let held = store.slides.filter { !$0.value.isCard }
        var found: [ProfMorning.Shown] = [], claimed: Set<String> = []
        // The deck written last first: it is where the night's slides went.
        for deck in store.decks.all.filter({ !$0.isTrashed }).sorted(by: { $0.updatedAt > $1.updatedAt }) {
            let new = ProfMorning.newSlides(
                in: deck.entries { held[$0] != nil }, sources: { held[$0]?.sourceIDs ?? [] }, added: added, since: since, claimed: &claimed
            )
            guard !new.isEmpty else { continue }
            let seen = store.storyMoves.seen(inDeck: deck.id)
            found += ProfMorning.shown(new.filter { !seen.contains($0) }, in: deck).filter { held[$0.slideID] != nil }
        }
        slides = found
        content.new = found.filter { $0.level == 0 }.compactMap { shown in held[shown.slideID].map { tile($0, id: $0.id.lowercased(), title: $0.title) } }
        content.hasNew = true

        let today = await MobileSlideReview.today(in: store, minutes: Int(goal.snapshot.today.goalSeconds / 60), added: added)
        guard !Task.isCancelled else { return }
        var tiles: [ProfMorningContent.Tile] = []
        for stop in today.dealt {
            if stop.kind == .slides {
                if let slide = held[stop.artifactID.lowercased()] { tiles.append(tile(slide, id: stop.artifactID, title: nil)) }
                continue
            }
            guard let page = store.pages.first(where: { $0.id == stop.artifactID }), let site = await story(page) else { continue }
            for figure in stop.figureIDs {
                // A line of argument is shown by the slide it is under, or by the story's first.
                let card = SlideReview.Item(scheduleID: figure, in: site.map).flatMap { $0.card.isEmpty ? nil : $0.card } ?? site.map.order[0]
                tiles.append(tile(card, id: figure, title: nil, of: site))
            }
        }
        guard !Task.isCancelled else { return }
        due = today.dealt
        content.explain = tiles
        content.hasExplain = true
    }

    private func story(_ card: MobileSpacePage) async -> ConceptStorySite? {
        guard let page = try? await MobileAnimationSiteStore.shared.page(forArtifactID: card.id, isAnimation: true) else { return nil }
        return await page.story(cardID: card.id, revision: card.bodyRevision)
    }

    private func tile(_ slide: MobileSpaceSlide, id: String, title: String?) -> ProfMorningContent.Tile {
        .init(id: id, title: title) { await MobileConceptThumbnails.shared.large(slide)?.cgImage }
    }

    private func tile(_ card: String, id: String, title: String?, of site: ConceptStorySite) -> ProfMorningContent.Tile {
        .init(id: site.cardID + "#" + id, title: title) { [pictures] in await pictures.picture(card, of: site) }
    }
}

/// Slides explained count toward the day's minutes, as cards do.
struct MobileSlideSittingClock: ViewModifier {
    @ObservedObject private var goal = MobileMemoryGoalModel.shared
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(TapGesture().onEnded { goal.noteActivity() })
            .onAppear {
                goal.setSceneActive(scenePhase == .active)
                goal.present()
            }
            .onDisappear {
                goal.dismiss()
                if let celebration = goal.celebration { goal.acknowledgeCelebration(celebration.id) }
            }
            .onChange(of: scenePhase) { _, phase in goal.setSceneActive(phase == .active) }
    }
}
