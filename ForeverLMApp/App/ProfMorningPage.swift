import AppKit
import SwiftUI

/// What the Mac read for Prof's morning.
struct ProfMorningRead {
    /// Each story with only its new slides on top.
    var stories: [ConceptStorySite] = []
    var isOvernight = false
    /// Today's slides to explain, a stop for each story, and those stories.
    var due: [SiteRecallDue] = []
    var dueStories: [String: ConceptStorySite] = [:]
    /// The slide for a canvas, with the stories its two slides are drawn from.
    var match: ProfMorning.Match?
    var canvasName = ""
    var matchStories: [String: ConceptStorySite] = [:]
}

extension StudioViewModel {
    /// The stories with slides about sources added these last days, all their cards still in them.
    private func newestStories(now: Date) async -> (sites: [ConceptStorySite], added: [String: Date]) {
        if !hasLoadedArtifactsOnce || artifactsReadFailed { await loadArtifacts() }
        let since = ProfMorning.newSince(now)
        let added = Dictionary(articles.lazy.filter { $0.dateAdded >= since }.map { ($0.id, $0.dateAdded) }, uniquingKeysWith: { first, _ in first })
        let cards = artifacts.filter { card in
            card.isAnimation && card.archivedAt == nil && !card.isHidden && card.teamID == nil && card.sourceIDs.contains { added[$0] != nil }
        }.sorted { $0.updatedAt > $1.updatedAt }
        var sites: [ConceptStorySite] = []
        for card in cards {
            guard !Task.isCancelled else { break }
            if let site = await conceptStorySite(of: card) { sites.append(site) }
        }
        return (sites, added)
    }

    /// The new slides nobody has looked through on this Mac.
    func readProfMorningSlides(now: Date = Date()) async -> (read: ProfMorningRead, all: [ConceptStorySite]) {
        let (sites, added) = await newestStories(now: now)
        var read = ProfMorningRead(), claimed: Set<String> = [], all: [ConceptStorySite] = []
        for site in sites {
            let new = ProfMorning.newSlides(in: site.map, added: added, since: ProfMorning.newSince(now), claimed: &claimed)
            guard !new.isEmpty else { continue }
            all.append(ConceptStorySite(cardID: site.cardID, address: site.address, map: ProfMorning.only(new, of: site.map), revision: site.revision))
            let seen = ConceptStoryPlace.held(for: site.cardID).seen
            let unseen = new.filter { !seen.contains($0) }
            guard !unseen.isEmpty else { continue }
            read.stories.append(ConceptStorySite(cardID: site.cardID, address: site.address, map: ProfMorning.only(unseen, of: site.map), revision: site.revision))
        }
        let calendar = Calendar.current
        let evening = calendar.date(byAdding: .hour, value: -6, to: calendar.startOfDay(for: now)) ?? now
        let shown = Set(read.stories.map(\.cardID))
        read.isOvernight = artifacts.contains { shown.contains($0.id) && $0.updatedAt >= evening }
        return (read, all)
    }

    /// Today's slides to explain: the same ones Memory's Start Review deals.
    func readProfMorningDue() async -> (due: [SiteRecallDue], stories: [String: ConceptStorySite]) {
        let waiting = await siteRecallDue()
        let today = SlideReview.today(waiting, minutes: MemoryReviewBudget.minutes, added: sourcesAdded(for: waiting)).dealt
        var stories: [String: ConceptStorySite] = [:]
        for due in today where due.kind == .story {
            if let card = artifacts.first(where: { $0.id == due.artifactID }) { stories[due.artifactID] = await conceptStorySite(of: card) }
        }
        return (today, stories)
    }

    /// One new slide that has much in common with one on a canvas; nothing once one was answered
    /// today. Nothing is put anywhere until the learner says so.
    func readProfMorningMatch(among new: [ConceptStorySite], now: Date = Date()) async -> (match: ProfMorning.Match, canvas: String, stories: [String: ConceptStorySite])? {
        let answered = ProfMorning.Answered(Preferences.value(Prefs.Memory.profMorningSuggestion))
        guard listsCanvases, !isActiveLibraryReadOnly, !new.isEmpty, answered.day != MemoryReviewGoal.dayKey(for: now) else { return nil }
        let canvases = listedCanvases.filter { !$0.isTrashed }
        let ids = canvases.map(\.id)
        // Canvases of thousands of cards take a while to read.
        let refs = await Task.detached(priority: .utility) {
            ids.map { id in (canvas: id, refs: (KnowledgeMapRows.storedLayout(mapID: id)?.placements.keys).map { $0.sorted() } ?? []) }
        }.value
        var stories: [String: ConceptStorySite] = [:]
        let placedStories = Set(refs.flatMap(\.refs).compactMap { KnowledgeMap.ItemRef($0)?.figureParts?.artifactID })
        for card in artifacts where placedStories.contains(card.id) && card.isAnimation {
            guard !Task.isCancelled else { return nil }
            stories[card.id] = await conceptStorySite(of: card)
        }
        let held = stories
        let titles = Dictionary(slides.map { ($0.ref, $0.title) }, uniquingKeysWith: { first, _ in first })
        let declined = Set(answered.declined)
        let match = await Task.detached(priority: .utility) { () -> ProfMorning.Match? in
            func slide(_ card: String, of site: ConceptStorySite) -> ProfMorning.Slide? {
                guard let place = site.map[card], LocalSiteServing.isFigureID(card) else { return nil }
                return ProfMorning.Slide(
                    ref: KnowledgeMap.figureRef(artifactID: site.cardID, page: SiteFilePath.entryFile, figureID: card),
                    title: place.card.title, words: place.card.words.joined(separator: "\n")
                )
            }
            let placed = refs.flatMap { canvas in
                canvas.refs.compactMap { ref -> (canvasID: String, slide: ProfMorning.Slide)? in
                    if let title = titles[ref] { return (canvas.canvas, ProfMorning.Slide(ref: ref, title: title)) }
                    guard let parts = KnowledgeMap.ItemRef(ref)?.figureParts, let site = held[parts.artifactID],
                          let slide = slide(parts.figureID, of: site) else { return nil }
                    return (canvas.canvas, ProfMorning.Slide(ref: ref, title: slide.title, words: slide.words))
                }
            }
            let candidates = new.flatMap { site in site.map.story.cards.compactMap { slide($0.id, of: site) } }.filter { !declined.contains($0.ref) }
            return ProfMorning.match(new: candidates, placed: placed)
        }.value
        guard let match, let canvas = canvases.first(where: { $0.id == match.canvasID }) else { return nil }
        for site in new { stories[site.cardID] = stories[site.cardID] ?? site }
        return (match, canvasDisplayName(canvas.id), stories)
    }

    /// One suggestion a day is answered; a slide turned down does not come back.
    func answerProfMorningSuggestion(declining ref: String? = nil, now: Date = Date()) {
        var answered = ProfMorning.Answered(Preferences.value(Prefs.Memory.profMorningSuggestion))
        answered.answer(on: MemoryReviewGoal.dayKey(for: now), declining: ref)
        Preferences.set(answered.text, for: Prefs.Memory.profMorningSuggestion)
    }

    /// A source a story's card names opens in the Reader, any other address in the browser.
    func openStoryLink(_ link: URL) {
        guard let source = ChatMarkdownView.sourceLink(from: link) else {
            NSWorkspace.shared.open(link)
            return
        }
        Task {
            await openLinkedSourceInReader(source.sourceID, at: source.seconds, passage: source.passage, page: source.page, figure: source.figure, beside: .chat)
        }
    }
}

/// Prof's page of today over the conversation (`ProfMorningView`), read from this Mac's library.
struct ProfMorningPane: View {
    let vm: StudioViewModel
    let windowState: StudioWindowState?
    let plan: () -> Void

    @State private var read = ProfMorningRead()
    @State private var content = ProfMorningContent()
    @State private var pictures = ProfMorningPictures()
    /// Counts the sittings ended here: what was looked through or explained is gone after each.
    @State private var sittings = 0

    var body: some View {
        ProfMorningView(day: Date(), content: content, actions: .init(
            start: { sit(stories: read.stories, due: read.due) },
            flip: { tile in sit(stories: read.stories, asked: tile, due: []) },
            explain: { sit(stories: [], due: read.due) },
            put: put,
            notNow: {
                vm.answerProfMorningSuggestion(declining: read.match?.new.ref)
                content.suggestion = nil
            },
            plan: plan
        ))
        .task(id: key) { await load() }
        .onDisappear { pictures.close() }
    }

    private var key: String {
        "\(vm.artifacts.count)#\(vm.siteFilesGeneration)#\(vm.siteRecallGeneration)#\(vm.articles.count)#\(sittings)#\(MemoryReviewGoal.dayKey(for: Date()))"
    }

    private func load() async {
        let today = await vm.profCalendarLines(now: Date())
        guard !Task.isCancelled else { return }
        content.today = today.map { "\($0.title) \($0.note.prefix(5))" }

        let slides = await vm.readProfMorningSlides()
        guard !Task.isCancelled else { return }
        read.stories = slides.read.stories
        content.new = read.stories.flatMap { site in site.map.story.cards.map { tile($0.id, title: $0.title, of: site) } }
        content.isOvernight = slides.read.isOvernight
        content.hasNew = true

        let due = await vm.readProfMorningDue()
        guard !Task.isCancelled else { return }
        (read.due, read.dueStories) = (due.due, due.stories)
        content.explain = read.due.flatMap { due in due.figureIDs.map { explainTile($0, of: due) } }
        content.hasExplain = true

        let match = await vm.readProfMorningMatch(among: slides.all)
        guard !Task.isCancelled else { return }
        read.match = match?.match
        content.suggestion = match.map { found in
            .init(canvas: found.canvas, beside: tile(found.match.beside, in: found.stories), new: tile(found.match.new, in: found.stories), shared: found.match.shared)
        }
    }

    // MARK: Pictures

    private func tile(_ card: String, title: String?, of site: ConceptStorySite) -> ProfMorningContent.Tile {
        .init(id: site.cardID + "#" + card, title: title) { [pictures] in await pictures.picture(card, of: site) }
    }

    /// A slide by its card on a canvas: a story's, or one of the library's own.
    private func tile(_ slide: ProfMorning.Slide, in stories: [String: ConceptStorySite]) -> ProfMorningContent.Tile {
        let item = KnowledgeMap.ItemRef(slide.ref)
        if let parts = item?.figureParts, let site = stories[parts.artifactID] { return tile(parts.figureID, title: slide.title, of: site) }
        return ownTile(item?.pictureRecordID ?? "", id: slide.ref, title: slide.title)
    }

    private func explainTile(_ figure: String, of due: SiteRecallDue) -> ProfMorningContent.Tile {
        let id = due.artifactID + "#" + figure
        if due.kind == .set { return .init(id: id, title: nil) { [vm] in await vm.slideSetPicture(figure, of: due) } }
        guard let site = read.dueStories[due.artifactID] else { return ownTile(due.artifactID, id: id, title: nil) }
        // A line of argument is shown by the slide it is under, or by the story's first.
        let item = SlideReview.Item(scheduleID: figure, in: site.map)
        let card = item.flatMap { $0.card.isEmpty ? nil : $0.card } ?? site.map.order[0]
        return .init(id: id, title: nil) { [pictures] in await pictures.picture(card, of: site) }
    }

    private func ownTile(_ recordID: String, id: String, title: String?) -> ProfMorningContent.Tile {
        let slide = vm.slide(id: recordID)
        return .init(id: id, title: title) {
            guard let slide, let figure = await LibraryDeckCard.figure(of: slide) else { return nil }
            return await KnowledgeMapFigurePictures.shared.smallPicture(for: figure, width: 960)?
                .cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
    }

    // MARK: What the buttons do

    private func sit(stories: [ConceptStorySite], asked: String? = nil, due: [SiteRecallDue]) {
        let card = asked.flatMap { tile -> (story: String, card: String)? in
            guard let story = stories.first(where: { tile.hasPrefix($0.cardID + "#") }) else { return nil }
            return (story.cardID, String(tile.dropFirst(story.cardID.count + 1)))
        }
        vm.startProfMorning(stories: stories, asked: card, due: due) { sittings += 1 }
    }

    private func put() {
        guard let match = read.match, let parts = KnowledgeMap.ItemRef(match.new.ref)?.figureParts else { return }
        vm.answerProfMorningSuggestion()
        content.suggestion = nil
        Task {
            await vm.putStorySlide(artifactID: parts.artifactID, cardID: parts.figureID, beside: match.beside.ref, onCanvas: match.canvasID, in: windowState)
        }
    }
}
