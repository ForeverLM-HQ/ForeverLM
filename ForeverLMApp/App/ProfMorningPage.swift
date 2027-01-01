import AppKit
import SwiftUI

/// What the Mac read for Prof's morning.
struct ProfMorningRead {
    /// The new slides nobody has looked through on this Mac, each with what is under it.
    var slides: [ProfMorning.Shown] = []
    var isOvernight = false
    /// Today's slides to explain, a stop for each slide or story, and the stories still to move.
    var due: [SiteRecallDue] = []
    var dueStories: [String: ConceptStorySite] = [:]
    /// The slide for a canvas, and the deck it is in.
    var match: ProfMorning.Match?
    var matchDeckID = ""
}

extension StudioViewModel {
    /// The new slides of the learner's decks: one for each source added these last days. `all` has
    /// those looked through already too.
    func readProfMorningSlides(now: Date = Date()) async -> (read: ProfMorningRead, all: [ProfMorning.Shown]) {
        if !hasLoadedArtifactsOnce || artifactsReadFailed { await loadArtifacts() }
        let since = ProfMorning.newSince(now)
        let added = Dictionary(articles.lazy.filter { $0.dateAdded >= since }.map { ($0.id, $0.dateAdded) }, uniquingKeysWith: { first, _ in first })
        var read = ProfMorningRead(), claimed: Set<String> = [], all: [ProfMorning.Shown] = []
        guard !added.isEmpty else { return (read, all) }
        // The deck written last first: it is where the night's slides went.
        for deck in listedLibraryDecks.filter({ !$0.isTrashed }).sorted(by: { $0.updatedAt > $1.updatedAt }) {
            let held = Dictionary(slides(ofDeck: deck).filter { !$0.slide.isCard }.map { ($0.slide.id.lowercased(), $0.slide) }, uniquingKeysWith: { first, _ in first })
            let new = ProfMorning.newSlides(
                in: deck.entries { held[$0] != nil }, sources: { held[$0]?.sourceIDs ?? [] }, added: added, since: since, claimed: &claimed
            )
            guard !new.isEmpty else { continue }
            all += ProfMorning.shown(new, in: deck).filter { held[$0.slideID] != nil }
            let seen = storyMoves.seen(inDeck: deck.id)
            read.slides += ProfMorning.shown(new.filter { !seen.contains($0) }, in: deck).filter { held[$0.slideID] != nil }
        }
        let calendar = Calendar.current
        let evening = calendar.date(byAdding: .hour, value: -6, to: calendar.startOfDay(for: now)) ?? now
        read.isOvernight = read.slides.contains { shown in (slide(id: shown.slideID)?.createdAt ?? .distantPast) >= evening }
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
    func readProfMorningMatch(among new: [ProfMorning.Shown], now: Date = Date()) async -> (match: ProfMorning.Match, canvas: String, deckID: String)? {
        let answered = ProfMorning.Answered(Preferences.value(Prefs.Memory.profMorningSuggestion))
        guard listsCanvases, !isActiveLibraryReadOnly, !new.isEmpty, answered.day != MemoryReviewGoal.dayKey(for: now) else { return nil }
        let canvases = listedCanvases.filter { !$0.isTrashed }
        let ids = canvases.map(\.id)
        let titles = Dictionary(slides.map { ($0.ref, $0.title) }, uniquingKeysWith: { first, _ in first })
        let declined = Set(answered.declined)
        let candidates = new.filter { $0.level == 0 }.compactMap { shown in slide(id: shown.slideID).map { (ref: $0.ref, title: $0.title, id: $0.id) } }
            .filter { !declined.contains($0.ref) }
        let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        // Canvases of thousands of cards take a while to read.
        let match = await Task.detached(priority: .utility) { () -> ProfMorning.Match? in
            let placed = ids.flatMap { id in
                (KnowledgeMapRows.storedLayout(mapID: id)?.placements.keys.sorted() ?? []).compactMap { ref in
                    titles[ref].map { (canvasID: id, slide: ProfMorning.Slide(ref: ref, title: $0)) }
                }
            }
            let read = candidates.map { slide -> ProfMorning.Slide in
                let page = LocalSiteSchemeHandler.siteDirectory(artifactID: slide.id, contentRoot: root).appendingPathComponent(SiteFilePath.entryFile)
                let html = (try? String(contentsOf: page, encoding: .utf8)) ?? ""
                let mark = try? SlidePage.slide(inHTML: html)
                let words = DeckSlidePage.words(inHTML: html) ?? mark.map { SlideReviewDeck.words(ofElement: $0.id, inHTML: html) } ?? ""
                return ProfMorning.Slide(ref: slide.ref, title: slide.title, words: words)
            }
            return ProfMorning.match(new: read, placed: placed)
        }.value
        guard let match, let canvas = canvases.first(where: { $0.id == match.canvasID }),
              let shown = new.first(where: { $0.slideID == KnowledgeMap.ItemRef(match.new.ref)?.id.lowercased() }) else { return nil }
        return (match, canvasDisplayName(canvas.id), shown.deckID)
    }

    /// One suggestion a day is answered; a slide turned down does not come back.
    func answerProfMorningSuggestion(declining ref: String? = nil, now: Date = Date()) {
        var answered = ProfMorning.Answered(Preferences.value(Prefs.Memory.profMorningSuggestion))
        answered.answer(on: MemoryReviewGoal.dayKey(for: now), declining: ref)
        Preferences.set(answered.text, for: Prefs.Memory.profMorningSuggestion)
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
            start: { sit(slides: read.slides, due: read.due) },
            flip: { tile in sit(slides: read.slides, asked: tile, due: []) },
            explain: { sit(slides: [], due: read.due) },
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
        read.slides = slides.read.slides
        content.new = read.slides.filter { $0.level == 0 }.map { ownTile($0.slideID, id: $0.slideID, title: vm.slide(id: $0.slideID)?.title) }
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
        read.matchDeckID = match?.deckID ?? ""
        content.suggestion = match.map { found in
            .init(canvas: found.canvas, beside: tile(found.match.beside), new: tile(found.match.new), shared: found.match.shared)
        }
    }

    // MARK: Pictures

    /// A slide by its card on a canvas.
    private func tile(_ slide: ProfMorning.Slide) -> ProfMorningContent.Tile {
        ownTile(KnowledgeMap.ItemRef(slide.ref)?.pictureRecordID ?? "", id: slide.ref, title: slide.title)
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

    private func sit(slides: [ProfMorning.Shown], asked: String? = nil, due: [SiteRecallDue]) {
        vm.startProfMorning(slides: slides, asked: asked, due: due, in: windowState) { sittings += 1 }
    }

    private func put() {
        guard let match = read.match, let deck = vm.libraryDecks.deck(read.matchDeckID),
              let slideID = KnowledgeMap.ItemRef(match.new.ref)?.pictureRecordID else { return }
        vm.answerProfMorningSuggestion()
        content.suggestion = nil
        Task {
            await vm.putDeckSlides(deck.block(of: slideID), beside: match.beside.ref, onCanvas: match.canvasID, in: windowState)
        }
    }
}

/// One slide of the morning on the Mac: its own page, live, and its picture until that is drawn.
struct ProfMorningStage: View {
    let slide: Slide
    let deckID: String
    let step: (ProfMorning.Step) -> Void
    let openLink: (URL) -> Void

    @State private var figure: KnowledgeMapFigureCard?
    @State private var picture: NSImage?
    @State private var liveAddress: String?

    var body: some View {
        ZStack {
            LibraryDeckStage(
                address: figure?.liveAddress,
                title: slide.title,
                onKey: { key in
                    switch key {
                    case "ArrowLeft", "PageUp": step(.previous)
                    case "ArrowUp": step(.out)
                    case "ArrowDown": step(.deeper)
                    case "ArrowRight", "PageDown": step(.next)
                    default: break
                    }
                },
                onLink: openLink,
                onShown: { liveAddress = $0 },
                menu: { nil },
                dragged: { (.slide(slide.id, deckID: deckID), picture) }
            )
            if liveAddress == nil || liveAddress != figure?.liveAddress {
                Group {
                    if let picture { Image(nsImage: picture).resizable().scaledToFit() } else { ProgressView() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .padding(StudioDesign.Spacing.large)
        .task(id: slide.id) {
            picture = LibraryDeckPictures.now(slide)
            figure = await LibraryDeckCard.figure(of: slide)
            guard !Task.isCancelled, let whole = await LibraryDeckPictures.prepare(slide, makes: false) else { return }
            picture = whole
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(slide.title)
    }
}
