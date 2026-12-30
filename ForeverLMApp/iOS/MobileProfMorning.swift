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
    @State private var stories: [ConceptStorySite] = []
    @State private var due: [SiteRecallDue] = []
    @State private var pictures = ProfMorningPictures()
    @State private var sitting: Sitting?
    /// A link opened once the slides are away.
    @State private var followed: URL?
    @State private var sittings = 0

    private struct Sitting: Identifiable {
        let id = UUID()
        let stories: [ConceptStorySite]
        var asked: (story: String, card: String)?
        let due: [SiteRecallDue]
    }

    var body: some View {
        ProfMorningView(day: Date(), content: content, actions: .init(
            start: { sitting = Sitting(stories: stories, due: due) },
            flip: flip,
            explain: { sitting = Sitting(stories: [], due: due) },
            plan: plan,
            chat: chat
        ))
        .task(id: "\(store.pages.count)#\(vm.sourcesByID.count)#\(sittings)") { await load() }
        .onAppear { goal.reload() }
        .onDisappear { pictures.close() }
        .fullScreenCover(item: $sitting) {
            sittings += 1
            if let followed { openLink(followed) }
            followed = nil
        } content: { sitting in
            ProfMorningSitting(stories: sitting.stories, asked: sitting.asked, explains: !sitting.due.isEmpty, openLink: { url in
                followed = url
                self.sitting = nil
            }, end: { self.sitting = nil }) {
                SlideSittingView(stops: sitting.due.map(MobileSlideReview.stop), cardsFollow: false, onActivity: { goal.noteActivity() }) { _ in
                    self.sitting = nil
                }
                .modifier(MobileSlideSittingClock())
            }
        }
    }

    private func flip(_ tile: String?) {
        let story = tile.flatMap { tile in stories.first { tile.hasPrefix($0.cardID + "#") }?.cardID }
        sitting = Sitting(
            stories: stories,
            asked: story.flatMap { story in tile.map { (story, String($0.dropFirst(story.count + 1))) } },
            due: []
        )
    }

    // MARK: Reading

    /// How many stories are fetched for the page: those about the newest sources.
    private static let mostStories = 8

    private func load() async {
        let now = Date(), since = ProfMorning.newSince(now)
        let added = vm.sourcesByID.mapValues(\.dateAdded)
        let newest = store.pages.filter { $0.spaceKind == .animation && !$0.isTrashed && !$0.isHidden && $0.teamID == nil }
            .map { page in (page: page, added: page.sourceIDs.compactMap { added[$0] }.max() ?? .distantPast) }
            .filter { $0.added >= since }
            .sorted { $0.added > $1.added }.prefix(Self.mostStories)
        var found: [ConceptStorySite] = [], claimed: Set<String> = []
        for entry in newest {
            guard let site = await story(entry.page) else { continue }
            guard !Task.isCancelled else { return }
            let seen = ConceptStoryPlace.held(for: site.cardID).seen
            let new = ProfMorning.newSlides(in: site.map, added: added, since: since, claimed: &claimed).filter { !seen.contains($0) }
            if !new.isEmpty {
                found.append(ConceptStorySite(cardID: site.cardID, address: site.address, map: ProfMorning.only(new, of: site.map), revision: site.revision))
            }
        }
        guard !Task.isCancelled else { return }
        stories = found
        content.new = found.flatMap { site in site.map.story.cards.map { tile($0.id, id: $0.id, title: $0.title, of: site) } }
        content.hasNew = true

        let today = await MobileSlideReview.today(among: store.pages, minutes: Int(goal.snapshot.today.goalSeconds / 60), added: added)
        guard !Task.isCancelled else { return }
        var tiles: [ProfMorningContent.Tile] = []
        for stop in today.dealt {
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
