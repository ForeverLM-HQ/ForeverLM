// Reviewing a site as itself: figure schedules, the figures a page marks,
// and the pages Memory's Review lists (docs/animations-design.md).

#if os(macOS)
import AppKit
#endif
import Testing
import Foundation
@testable import ForeverLM

struct SiteRecallTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func day(_ offset: Int, hour: Int = 10) -> Date {
        let start = Date(timeIntervalSince1970: 1_796_688_000) // 2026-12-08 00:00 UTC
        return start.addingTimeInterval(Double(offset) * 86_400 + Double(hour) * 3_600)
    }

    @Test("A figure never graded is due; Got it waits 3 days then 2.5 times longer, Partly a little longer, Missed comes back tomorrow")
    func scheduling() {
        let figure = SiteRecallFigure(page: "coral/index.html", id: "maskStrip", question: "Which positions are masked?")
        var state = SiteRecallState()
        #expect(state.isDue(figure, at: day(0), calendar: calendar))

        state = state.graded(figure, .got, at: day(0), calendar: calendar)
        #expect(state.entries[figure.key]?.intervalDays == 3)
        #expect(!state.isDue(figure, at: day(2, hour: 23), calendar: calendar))
        #expect(state.isDue(figure, at: day(3, hour: 0), calendar: calendar))
        #expect(state.nextDue(among: [figure], at: day(1), calendar: calendar) == calendar.startOfDay(for: day(3)))

        state = state.graded(figure, .got, at: day(3), calendar: calendar)
        #expect(state.entries[figure.key]?.intervalDays == 8)
        state = state.graded(figure, .partly, at: day(11), calendar: calendar)
        #expect(state.entries[figure.key]?.intervalDays == 10)
        state = state.graded(figure, .missed, at: day(21), calendar: calendar)
        let entry = state.entries[figure.key]
        #expect(entry?.intervalDays == 1)
        #expect(entry?.reviews == 4)
        #expect(entry?.lapses == 1)
        #expect(entry?.lastGrade == .missed)
        #expect(state.isDue(figure, at: day(22), calendar: calendar))

        #expect(SiteRecallState.nextInterval(after: nil, grade: .partly) == 1)
        #expect(SiteRecallState.nextInterval(after: 300, grade: .got) == 365)
    }

    @Test("The row round-trips with sorted keys, its absence is no grades, and an unreadable entry is left out")
    func storedRow() throws {
        let figure = SiteRecallFigure(page: "index.html", id: "hist", question: "")
        let state = SiteRecallState().graded(figure, .got, at: day(0), calendar: calendar)
        let text = try #require(state.storedValue)
        #expect(text.contains("\"index.html#hist\""))
        #expect(SiteRecallState(storedValue: text) == state)
        #expect(SiteRecallState().storedValue == nil)
        #expect(SiteRecallState(storedValue: nil).isEmpty)
        #expect(SiteRecallState(storedValue: "{\"index.html#x\": {\"grade\": \"maybe\"}}").isEmpty)
        #expect(SiteRecallState.key(artifactID: "a1") == "site.recall.a1")
        #expect(SiteRecallState.artifactID(fromKey: "site.recall.a1") == "a1")
        #expect(SiteRecallState.artifactID(fromKey: "site.recall.") == nil)
    }

    @Test("A page's figures are its elements with data-recall and a valid id, in page order, each once")
    func figuresOfAPage() {
        let html = """
        <figure id="hist" class="f" data-recall="What does the histogram look like after ln(1 + x)?">…</figure>
        <svg data-recall='Draw the &quot;mask&quot; strip' id='maskStrip'></svg>
        <div data-recall="" data-recall-id="embed"></div>
        <div data-recall="No id here"></div>
        <div id="bad id" data-recall="Invalid id"></div>
        <figure id="hist" data-recall="Twice"></figure>
        <p id="plain">Not a figure</p>
        """
        let figures = SiteRecallFigures.figures(inHTML: html, page: "coral/index.html")
        #expect(figures.map(\.id) == ["hist", "maskStrip", "embed"])
        #expect(figures[0].question == "What does the histogram look like after ln(1 + x)?")
        #expect(figures[1].question == "Draw the \"mask\" strip")
        #expect(figures[2].question == SiteRecallFigures.defaultQuestion)
        #expect(figures.allSatisfy { $0.page == "coral/index.html" })
    }

    @Test("The pages with figures due are read from the site folder, leaving out ForeverLM's own files and figures not yet due")
    func duePages() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        try fm.createDirectory(at: folder.appendingPathComponent("coral"), withIntermediateDirectories: true)
        try fm.createDirectory(at: folder.appendingPathComponent("foreverlm"), withIntermediateDirectories: true)
        try Data("<p>Start</p>".utf8).write(to: folder.appendingPathComponent("index.html"))
        try Data("<div id=\"a\" data-recall=\"A?\"></div><div id=\"b\" data-recall=\"B?\"></div>".utf8)
            .write(to: folder.appendingPathComponent("coral/index.html"))
        try Data("<div id=\"c\" data-recall=\"C?\"></div>".utf8).write(to: folder.appendingPathComponent("foreverlm/cards.html"))

        let graded = SiteRecallState().graded(SiteRecallFigure(page: "coral/index.html", id: "a", question: ""), .got, at: day(0), calendar: calendar)
        let due = SiteRecallFigures.due(artifactID: "site-1", title: "Walkthroughs", siteDirectory: folder, state: graded, at: day(1), calendar: calendar)
        #expect(due == [SiteRecallDue(artifactID: "site-1", title: "Walkthroughs", page: "coral/index.html", figureIDs: ["b"], figureCount: 2)])
        #expect(MemoryPane.siteRecallDetail(due[0]) == "1 of 2 figures due · coral/index.html")

        let later = SiteRecallFigures.due(artifactID: "site-1", title: "Walkthroughs", siteDirectory: folder, state: graded, at: day(3), calendar: calendar)
        #expect(later.first?.figureIDs == ["a", "b"])
        #expect(MemoryPane.siteRecallDetail(later[0]) == "2 figures due · coral/index.html")
    }

    @Test("The recall address opens the page with the due figures named, and the bridge passes only valid grades")
    func recallAddress() throws {
        let url = try #require(SiteRecallFigures.recallURL(artifactID: "ABC-1", page: "coral/index.html", figureIDs: ["a", "b"]))
        #expect(url.absoluteString == "foreverlm-site://abc-1/coral/index.html?recall=a,b")
        #expect(LocalSiteServing.siteID(from: url) == "abc-1")
        #expect(LocalSiteServing.recallBridgeScript.contains("event.data.foreverlmRecall"))
        #expect(LocalSiteServing.recallBridgeScript.contains("window.webkit.messageHandlers.foreverlmRecall"))
        #expect(LocalSiteServing.recallBridgeScript.contains("['got', 'partly', 'missed']"))
    }

    // MARK: Figures as Canvas cards (docs/knowledge-map-design.md, "Site figures on the Canvas")

    @Test("A figure's ref carries its site, page and element id, and parses back; other kinds have no figure parts")
    func figureRef() throws {
        let ref = KnowledgeMap.figureRef(artifactID: "A1B2", page: "coral/index.html", figureID: "mask-strip")
        #expect(ref == "figure:A1B2/coral/index.html#mask-strip")
        let item = try #require(KnowledgeMap.ItemRef(ref))
        #expect(item.kind == .figure)
        let parts = try #require(item.figureParts)
        #expect(parts.artifactID == "A1B2")
        #expect(parts.page == "coral/index.html")
        #expect(parts.figureID == "mask-strip")
        #expect(KnowledgeMap.ItemRef("figure:A1B2/index.html")?.figureParts == nil)
        #expect(KnowledgeMap.ItemRef("figure:A1B2#x")?.figureParts == nil)
        #expect(KnowledgeMap.ItemRef("page:src:3")?.figureParts == nil)
    }

    @Test("A site's figures read start page first, each page's in page order; pages that mark none are left out")
    func figuresByPage() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("site-figures-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("foreverlm", isDirectory: true), withIntermediateDirectories: true)
        try Data("<div id=\"z\" data-recall=\"Z?\"></div><div id=\"y\" data-recall=\"Y?\"></div>".utf8).write(to: folder.appendingPathComponent("index.html"))
        try Data("<div id=\"a\" data-recall=\"A?\"></div>".utf8).write(to: folder.appendingPathComponent("about.html"))
        try Data("<p>No figures.</p>".utf8).write(to: folder.appendingPathComponent("credits.html"))
        try Data("<div id=\"c\" data-recall=\"C?\"></div>".utf8).write(to: folder.appendingPathComponent("foreverlm/cards.html"))
        let read = SiteRecallFigures.figuresByPage(inSite: folder)
        #expect(read.map(\.page) == ["index.html", "about.html"])
        #expect(read.first?.figures.map(\.id) == ["z", "y"])
    }

    @Test("A page's content stamp changes with the page, a picture it names or a shared script, and not with another page's")
    func contentStamps() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("site-stamps-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("img"), withIntermediateDirectories: true)
        func write(_ text: String, _ path: String) throws { try Data(text.utf8).write(to: folder.appendingPathComponent(path)) }
        try write("<a href=\"who.html\">Who</a>", "index.html")
        try write("<img src=\"img/the%20man.webp\">", "who.html")
        try write("<img src=\"img/cell.jpg\">", "cell.html")
        try write("man", "img/the man.webp")
        try write("cell", "img/cell.jpg")
        try write("loose", "img/frame-1.png")
        try write("/* */", "style.css")
        let pages = ["index.html", "who.html", "cell.html"]
        var last = SiteRecallFigures.contentStamps(inSite: folder, pages: pages)
        #expect(Set(last.keys) == Set(pages))
        #expect(SiteRecallFigures.contentStamps(inSite: folder, pages: pages) == last)
        func changed(by text: String, _ path: String) throws -> [String] {
            try write(text, path)
            let now = SiteRecallFigures.contentStamps(inSite: folder, pages: pages)
            defer { last = now }
            return pages.filter { now[$0] != last[$0] }
        }
        #expect(try changed(by: "another man", "img/the man.webp") == ["who.html"])
        #expect(try changed(by: "<p>New</p><img src=\"img/cell.jpg\">", "cell.html") == ["cell.html"])
        #expect(try changed(by: "body{}", "style.css") == pages)
        // Nothing names it: a script may put its address together.
        #expect(try changed(by: "looser", "img/frame-1.png") == pages)
        // A script counts for the page that names it, and so does what the script names.
        try write("<img src=\"img/the man.webp\"><script src=\"who.js\"></script>", "who.html")
        try write("import './shared.js'", "who.js")
        try write("// 1", "shared.js")
        last = SiteRecallFigures.contentStamps(inSite: folder, pages: pages)
        #expect(try changed(by: "import './shared.js' // 2", "who.js") == ["who.html"])
        #expect(try changed(by: "// two", "shared.js") == ["who.html"])
        // A page that frames another is drawn from the other's files too.
        try write("<iframe src=\"cell.html\"></iframe>", "index.html")
        last = SiteRecallFigures.contentStamps(inSite: folder, pages: pages)
        #expect(try changed(by: "a new cell", "img/cell.jpg") == ["index.html", "cell.html"])
        // Every file saved again as it was: nothing changed.
        #expect(try changed(by: "a new cell", "img/cell.jpg") == [])
        #expect(SiteRecallFigures.contentStamps(inSite: folder, pages: ["gone.html"]).isEmpty)
    }

    @Test("Figure cards are as tall as a clip of their picture, named by their question, with their site under it")
    func figureNodes() {
        let figure = KnowledgeMapFigureCard(
            artifactID: "A1", siteID: "s1", siteTitle: "Neubauer 1997", revision: 1,
            page: "index.html", figureID: "pcr-atp", question: "What did PCr/ATP predict?", isDue: true
        )
        let unknown = KnowledgeMapModel.figureNodes([figure], aspects: [:])
        #expect(unknown.first?.kind == "figure")
        #expect(unknown.first?.title == "What did PCr/ATP predict?")
        #expect(unknown.first?.sub == "Neubauer 1997 · due to recall")
        #expect(unknown.first?.h == KnowledgeMap.clipHeight(aspect: nil))
        let wide = KnowledgeMapModel.figureNodes([figure], aspects: [figure.ref: 2])
        #expect(wide.first?.h == KnowledgeMap.clipHeight(aspect: 2))
        #expect(figure.siteRef == "doc:A1")
    }

    @Test("A site's slide is a card of the slide alone, however it is marked and before it is photographed")
    func slideNodes() {
        var figure = KnowledgeMapFigureCard(
            artifactID: "A1", siteID: "s1", siteTitle: "Norn · Slides", revision: 1,
            page: "index.html", figureID: "why", question: "Why age?", recalls: false
        )
        let slide = KnowledgeMapModel.figureNodes([figure], aspects: [figure.ref: 16.0 / 9]).first
        #expect(slide?.slide == true)
        #expect(slide?.h == 135)
        #expect(slide?.title == "Why age?" && slide?.sub == "Norn · Slides")
        #expect(KnowledgeMapModel.figureNodes([figure], aspects: [figure.ref: 2]).first?.slide == nil)
        // Not photographed yet, or not to be: 0.
        for aspects in [[:], [figure.ref: 0.0]] {
            let fresh = KnowledgeMapModel.figureNodes([figure], aspects: aspects).first
            #expect(fresh?.slide == true && fresh?.h == 135)
        }
        figure.recalls = true
        let asked = KnowledgeMapModel.figureNodes([figure], aspects: [figure.ref: 16.0 / 9]).first
        #expect(asked?.slide == true && asked?.h == 135)
        #expect(KnowledgeMapModel.figureNodes([figure], aspects: [:]).first?.slide == nil)
        figure.figureID = KnowledgeMap.wholePageFigureID
        #expect(KnowledgeMapModel.figureNodes([figure], aspects: [figure.ref: 16.0 / 9]).first?.slide == nil)
    }

    @Test("A slide on a canvas keeps its shape at any width, whatever height it was given")
    @MainActor
    func slideHeights() throws {
        let figure = KnowledgeMapFigureCard(
            artifactID: "A1", siteID: "s1", siteTitle: "S", revision: 1,
            page: "index.html", figureID: "why", question: "Why age?", recalls: false
        )
        let suite = try #require(UserDefaults(suiteName: "SiteRecallTests.\(UUID().uuidString)"))
        KnowledgeMapRows.$overrideDefaults.withValue(.init(defaults: suite)) {
            let map = KnowledgeMapModel(mapID: KnowledgeMap.firstCanvasID)
            map.figureCards[figure.ref] = figure
            map.place([(ref: figure.ref, x: 0, y: 0)])
            #expect(map.cardHeight(of: figure.ref) == 135)
            _ = map.setCardSize(figure.ref, w: 720, h: nil)
            #expect(map.cardHeight(of: figure.ref) == 405)
            _ = map.setCardSize(figure.ref, w: nil, h: 200)
            #expect(map.cardHeight(of: figure.ref) == 405)
        }
    }

    @Test("A canvas opens with the cards it had last, keeps them while the library is read, and lets go of one that is gone")
    @MainActor
    func keptCards() throws {
        func slide(_ id: String) -> KnowledgeMapFigureCard {
            KnowledgeMapFigureCard(
                artifactID: "A1", siteID: "s1", siteTitle: "S", revision: 1,
                page: "index.html", figureID: id, question: "Why age?", recalls: false, contentStamp: "c1"
            )
        }
        let here = slide("why"), gone = slide("old")
        func build(_ map: KnowledgeMapModel, _ figures: [KnowledgeMapFigureCard], read: Bool) {
            map.rebuildContent(articles: [], ideas: [], notebooks: [], chats: [], artifacts: [], firstHighlights: [:], figures: figures, libraryIsRead: read)
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("KeptCards-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = KnowledgeMapKeptCards.fileURL(mapID: "cnv-1/2", in: folder)
        #expect(file.lastPathComponent == "cnv-1_2.json")
        let suite = try #require(UserDefaults(suiteName: "SiteRecallTests.\(UUID().uuidString)"))
        try KnowledgeMapRows.$overrideDefaults.withValue(.init(defaults: suite)) {
            let before = KnowledgeMapModel(mapID: KnowledgeMap.firstCanvasID)
            #expect(before.content.partial == true && before.cardsToKeep == nil)
            before.place([(ref: here.ref, x: 0, y: 0), (ref: gone.ref, x: 300, y: 0)])
            before.noteFigureAspects([here.ref: 16.0 / 9])
            build(before, [here, gone, slide("elsewhere")], read: true)
            let kept = try #require(before.cardsToKeep)
            #expect(Set(kept.nodes.map(\.ref)) == [here.ref, gone.ref] && kept.figures.count == 2)
            try kept.write(to: file)
            #expect(KnowledgeMapKeptCards.read(from: file) == kept)

            // A launch with nothing kept waits for its cards, and says so.
            let first = KnowledgeMapModel(mapID: KnowledgeMap.firstCanvasID)
            #expect(first.awaitsCards)
            build(first, [], read: false)
            #expect(first.awaitsCards)
            build(first, [here, gone], read: true)
            #expect(!first.awaitsCards && first.placedCount == 2)

            // The next launch: whole at once, and while nothing is read yet.
            let after = KnowledgeMapModel(mapID: KnowledgeMap.firstCanvasID)
            after.showKeptCards(kept)
            #expect(after.nodesByRef[here.ref]?.slide == true && after.figureAspects[here.ref] == 16.0 / 9)
            #expect(after.content.partial == true && after.cardsToKeep == nil && !after.awaitsCards)
            build(after, [], read: false)
            #expect(after.placedCount == 2 && after.figureCards[gone.ref] == gone && after.content.partial == true)
            build(after, [here], read: true)
            #expect(after.placedCount == 1 && after.figureCards[gone.ref] == nil && after.content.partial == nil)
            // Pictures are sent for the cards on the canvas, not for the library.
            build(after, [here, slide("elsewhere")], read: true)
            #expect(after.nodesByRef[slide("elsewhere").ref] != nil && !after.drawnRefs.contains(slide("elsewhere").ref))
        }
        // A read that ends after a later one builds nothing.
        let map = KnowledgeMapModel(mapID: KnowledgeMap.firstCanvasID)
        let early = map.beginContentRead(), late = map.beginContentRead()
        #expect(map.finishContentRead(late) && !map.finishContentRead(early))
    }

    @Test("Ten refreshes of a canvas at once read the library twice at most, and the last asker's change is in")
    @MainActor
    func readsOneAtATime() async {
        @MainActor final class Log {
            var library = 0, running = 0, most = 0, seen: [Int] = []
        }
        let map = KnowledgeMapModel(mapID: KnowledgeMap.firstCanvasID), log = Log()
        let asked = (1...10).map { change in
            Task { @MainActor in
                log.library = change
                await map.readContent {
                    log.running += 1
                    log.most = max(log.most, log.running)
                    log.seen.append(log.library)
                    try? await Task.sleep(for: .milliseconds(20))
                    log.running -= 1
                }
                #expect((log.seen.last ?? 0) >= change)
            }
        }
        for task in asked { await task.value }
        #expect(log.seen.count <= 2 && log.most == 1 && log.seen.last == 10)
        #expect(map.contentReadRest > 0, "a read nobody waits for rests first")
        await map.readContent { log.seen.append(11) }
        #expect(log.seen.last == 11, "one that is waited for does not")
    }

    @Test("Reads whose askers can wait rest after the last one, and one read serves all who asked meanwhile")
    @MainActor
    func readsRest() async {
        @MainActor final class Log { var library = 0, seen: [Int] = [] }
        let reads = ReadsInTurn(), log = Log()
        func ask() async {
            await reads.runWhenRested(times: 1_000, atMost: 0.5) {
                log.seen.append(log.library)
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        await ask()
        #expect(log.seen == [0], "the first change is read at once")
        let ended = ProcessInfo.processInfo.systemUptime
        let asked = (1...5).map { change in
            Task { @MainActor in
                log.library = change
                await ask()
            }
        }
        for task in asked { await task.value }
        #expect(log.seen == [0, 5])
        #expect(ProcessInfo.processInfo.systemUptime - ended > 0.4)
    }

    @Test("A digest is written in lowercase, two digits a byte, and an author is judged as before")
    func quickReads() {
        #expect([UInt8]([0, 9, 10, 171, 255]).hexString == "00090aabff")
        #expect(SourceAuthor.containsMarkup("<title>") && SourceAuthor.containsMarkup("name=\"viewport\""))
        #expect(!SourceAuthor.containsMarkup("Jane Doe") && !SourceAuthor.containsMarkup("Alan <> Zara"))
    }

    #if os(macOS)
    @Test("A slide photographed from its page is a slide: one that fills the page, and one with room round it; another shape keeps its margin", .timeLimit(.minutes(1)))
    @MainActor
    func slidePhotographs() async throws {
        let siteID = "slide-photograph-\(UUID().uuidString.lowercased())"
        let folder = LocalSiteSchemeHandler.siteDirectory(artifactID: siteID, contentRoot: URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        func page(_ style: String) -> String {
            """
            <!doctype html><style>body,figure{margin:0}figure{background:#fff;\(style)}</style>
            <figure id="why" data-canvas="Why age?">Why age?</figure>
            """
        }
        let pages = [
            "fills.html": page("width:100%;aspect-ratio:16/9"),
            "inset.html": page("width:640px;aspect-ratio:16/9;margin:40px"),
            "square.html": page("width:400px;height:400px;margin:40px"),
        ]
        for (name, html) in pages { try Data(html.utf8).write(to: folder.appendingPathComponent(name)) }
        let cards = pages.keys.sorted().map {
            KnowledgeMapFigureCard(artifactID: siteID, siteID: siteID, siteTitle: "S", revision: 1, page: $0, figureID: "why", question: "Why age?", recalls: false)
        }
        let pictures = await KnowledgeMapFigurePictures.shared.pictures(for: cards)
        let aspects = pictures.compactMapValues(KnowledgeMapFigurePictures.aspect(of:))
        let slides = KnowledgeMapModel.figureNodes(cards, aspects: aspects).map { $0.slide == true }
        #expect(slides == [true, true, false], "\(aspects)")
        #expect(pictures[cards[2].ref]?.size == CGSize(width: 416, height: 416))
    }

    @Test("A slide whose picture was replaced is photographed again, never using its previous photograph; a photograph of a page saved meanwhile is not kept", .timeLimit(.minutes(1)))
    @MainActor
    func slidePhotographedAgain() async throws {
        let siteID = "slide-again-\(UUID().uuidString.lowercased())"
        let folder = LocalSiteSchemeHandler.siteDirectory(artifactID: siteID, contentRoot: URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        try Data("""
        <!doctype html><style>body,figure{margin:0}figure{width:100%;aspect-ratio:16/9}img{width:100%;height:100%;display:block}</style>
        <figure id="who" data-canvas="Who?"><img src="who.svg"></figure>
        """.utf8).write(to: folder.appendingPathComponent("who.html"))
        func paint(_ color: String) throws -> KnowledgeMapFigureCard {
            try Data("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 16 9\"><rect width=\"16\" height=\"9\" fill=\"\(color)\"/></svg>".utf8)
                .write(to: folder.appendingPathComponent("who.svg"))
            return KnowledgeMapFigureCard(
                artifactID: siteID, siteID: siteID, siteTitle: "S", revision: 1, page: "who.html", figureID: "who", question: "Who?", recalls: false,
                contentStamp: SiteRecallFigures.contentStamps(inSite: folder, pages: ["who.html"])["who.html"]
            )
        }
        func isRed(_ image: NSImage?) -> Bool? {
            guard let cgImage = image?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let color = NSBitmapImageRep(cgImage: cgImage).colorAt(x: cgImage.width / 2, y: cgImage.height / 2)?.usingColorSpace(.sRGB) else { return nil }
            return color.redComponent > color.blueComponent
        }
        let store = KnowledgeMapFigurePictures.shared
        let red = try paint("#ff0000")
        #expect(isRed(await store.pictures(for: [red])[red.ref]) == true)
        let blue = try paint("#0000ff")
        #expect(blue.liveAddress != red.liveAddress)
        #expect(await store.readyPictures(for: [blue], width: KnowledgeMapFigureFiles.wholeWidth).isEmpty)
        // Asked for as the red page was, after a save made it blue again.
        var outdated = red
        outdated.contentStamp = "outdated"
        #expect(await store.pictures(for: [outdated]).isEmpty)
        #expect(!store.isMissing(outdated))
        #expect(isRed(await store.pictures(for: [blue])[blue.ref]) == false)
        let ready = await store.readyPictures(for: [blue], width: KnowledgeMapFigureFiles.wholeWidth)
        let encoded = try #require(ready[blue.ref])
        #expect(isRed(NSImage(data: encoded.jpeg)) == false)
    }

    @Test("A page that never finishes loading gives up its place after its time, and its figure can be tried again; one its page does not hold is noted as not there", .timeLimit(.minutes(1)))
    @MainActor
    func pageThatNeverLoads() async throws {
        // Takes connections and never answers.
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        try #require(listener >= 0)
        defer { close(listener) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, size) == 0 && listen(listener, 8) == 0 && getsockname(listener, $0, &size) == 0
            }
        }
        try #require(bound)
        let siteID = "slide-stuck-\(UUID().uuidString.lowercased())"
        let folder = LocalSiteSchemeHandler.siteDirectory(artifactID: siteID, contentRoot: URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        try Data("<!doctype html><figure id=\"why\">Why?</figure>".utf8).write(to: folder.appendingPathComponent("why.html"))

        let photographer = ArtifactPagePhotographer.shared
        let stuck = try #require(URL(string: "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))/"))
        let shots = await photographer.figures(url: stuck, elementIDs: ["why"], loadTimeout: .seconds(1))
        #expect(shots.images.isEmpty && shots.notThere.isEmpty)
        let page = try #require(URL(string: "\(LocalSiteServing.scheme)://\(siteID)/why.html"))
        let found = await photographer.figures(url: page, elementIDs: ["why", "who"])
        #expect(Set(found.images.keys) == ["why"])
        #expect(found.notThere == ["who"])
    }

    @Test("A slide's kept picture goes to the canvas no wider than it is asked for, with the size its page drew it at; one kept among the thumbnails moves to the slides; a file that is no picture is not one")
    @MainActor
    func keptSlidePictures() async throws {
        func card(_ id: String) -> KnowledgeMapFigureCard {
            KnowledgeMapFigureCard(artifactID: "kept-\(UUID().uuidString)", siteID: "s", siteTitle: "S", revision: 1, page: "index.html", figureID: id, question: "Q")
        }
        let kept = card("kept"), earlier = card("earlier"), broken = card("broken"), never = card("never")
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2240, pixelsHigh: 1260, bitsPerSample: 8, samplesPerPixel: 3,
            hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let image = try #require(bitmap.cgImage)
        let caches = [ThumbnailDiskCache.shared, .slides, .smallSlides]
        let keys = [kept, earlier, broken].map(KnowledgeMapFigurePictures.cacheKey)
        defer { for cache in caches { for key in keys { try? FileManager.default.removeItem(at: cache.cacheFileURL(for: key)) } } }
        await KnowledgeMapFigureFiles.keep(image, size: CGSize(width: 1120, height: 630), for: keys[0])
        let jpeg = try #require(bitmap.representation(using: .jpeg, properties: [:]))
        await ThumbnailDiskCache.shared.store(jpeg: jpeg, for: keys[1])
        await ThumbnailDiskCache.slides.store(jpeg: Data("no picture".utf8), for: keys[2])

        let store = KnowledgeMapFigurePictures.shared
        for (asked, drawn) in [(160, 160), (640, 640), (KnowledgeMapFigureFiles.wholeWidth, 2240)] {
            let ready = await store.readyPictures(for: [kept, earlier, broken, never], width: asked)
            #expect(Set(ready.keys) == [kept.ref, earlier.ref])
            for picture in ready.values {
                #expect(NSBitmapImageRep(data: picture.jpeg)?.pixelsWide == drawn)
                #expect(picture.width == 1120)
                #expect(picture.aspect == 1120.0 / 630.0)
            }
        }
        #expect(!FileManager.default.fileExists(atPath: ThumbnailDiskCache.shared.cacheFileURL(for: keys[1]).path))
        // Its whole photograph thrown out, a slide still has its small one.
        try FileManager.default.removeItem(at: ThumbnailDiskCache.slides.cacheFileURL(for: keys[0]))
        #expect(await store.readyPictures(for: [kept], width: 160).count == 1)
        #expect(await store.readyPictures(for: [kept], width: 640).isEmpty)
    }

    @Test("What the canvas's page asks for is read as cards and widths, and anything else is left out")
    func pictureWants() {
        let list = KnowledgeMapPictureWant.list([["slide:a", 640], ["slide:b"], [3, 4], ["slide:c", 0], ["slide:d", 160]] as [Any])
        #expect(list == [KnowledgeMapPictureWant(ref: "slide:a", width: 640), KnowledgeMapPictureWant(ref: "slide:d", width: 160)])
        #expect(KnowledgeMapPictureWant.list(nil).isEmpty)
    }

    @Test("The shapes of many kept pictures build the cards again once, not at each few")
    @MainActor
    func shapesNotedTogether() {
        let map = KnowledgeMapModel(mapID: KnowledgeMap.firstCanvasID)
        let before = map.figureShapesRevision
        map.noteFigureAspects(["figure:a": 1.5], rebuilds: false)
        map.noteFigureAspects(["figure:b": 1.5], rebuilds: false)
        #expect(map.figureShapesRevision == before)
        #expect(map.figureAspects["figure:a"] == 1.5)
        map.noteFigureAspects([:])
        #expect(map.figureShapesRevision == before + 1)
        map.noteFigureAspects(["figure:b": 1.5])
        #expect(map.figureShapesRevision == before + 1)
    }
    #endif

    @Test("data-canvas marks a Canvas card that recall never asks: its caption, or its id in words; recall alone reads none of them")
    func canvasMarks() {
        let html = """
        <div id="spin" data-canvas="The CK shuttle, turning"></div>
        <svg id="krebs-cycle_flow" data-canvas></svg>
        <figure id="bars" data-recall="What did PCr/ATP predict?" data-canvas="ignored"></figure>
        <div data-canvas="No id"></div>
        """
        let both = SiteRecallFigures.figures(inHTML: html, page: "index.html", canvasMarks: true)
        #expect(both.map(\.id) == ["spin", "krebs-cycle_flow", "bars"])
        #expect(both.map(\.recalls) == [false, false, true])
        #expect(both.map(\.question) == ["The CK shuttle, turning", "Krebs cycle flow", "What did PCr/ATP predict?"])
        #expect(SiteRecallFigures.figures(inHTML: html, page: "index.html").map(\.id) == ["bars"])
    }

    @Test("A figure plays in place from the site server with only it shown; an animation's whole page asks for no element")
    func liveAddress() {
        let figure = KnowledgeMapFigureCard(artifactID: "A1", siteID: "s1", siteTitle: "S", revision: 1, page: "deep dive/index.html", figureID: "spin", question: "q")
        #expect(figure.liveAddress == "foreverlm-site://s1/deep%20dive/index.html?figure=spin&v=1")
        #expect(KnowledgeMapModel.figureNodes([figure], aspects: [:]).first?.live == figure.liveAddress)
        let whole = KnowledgeMapFigureCard(artifactID: "A2", siteID: "s2", siteTitle: "Krebs", revision: 1, page: "index.html", figureID: KnowledgeMap.wholePageFigureID, question: "Krebs")
        #expect(whole.isWholePage)
        #expect(whole.liveAddress == "foreverlm-site://s2/index.html?figure=@page&v=1")
        #expect(KnowledgeMap.ItemRef(whole.ref)?.figureParts?.figureID == "@page")
        #expect(!LocalSiteServing.isFigureID(KnowledgeMap.wholePageFigureID))
        #expect(LocalSiteServing.canvasLiveScript.contains("foreverlmLive"))
        #expect(LocalSiteServing.canvasLiveScript.contains("foreverlmPress"), "A slide's Sources answers the Canvas's first click")
        #expect(LocalSiteServing.canvasLiveScript.contains("foreverlmLive: { menu:"), "A right-click on a live slide opens the Canvas's menu")
    }

    @Test("A card's schedule goes on at its slide: the same day, reviews and lapses; two cards add up and the sooner day wins")
    func carriesACardsSchedule() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        func day(_ number: Int) -> Date { Date(timeIntervalSince1970: Double(1_800_057_600 + number * 86_400)) }
        func schedule(last: Int, due: Int, reviews: Int, lapses: Int) -> MemorySchedule {
            MemorySchedule(memoryItemID: "m", dueAt: day(due).addingTimeInterval(3600), lastAttemptAt: day(last), repetitionCount: reviews, lapseCount: lapses)
        }
        let key = SiteRecallState.entryKey(page: "index.html", figureID: "liver")
        let one = SiteRecallState().carrying(schedule(last: 0, due: 20, reviews: 4, lapses: 1), lastGrade: .got, to: key, calendar: calendar)
        #expect(one.entries[key] == SiteRecallState.Entry(intervalDays: 20, due: day(20), reviews: 4, lapses: 1, lastReviewed: day(0), lastGrade: .got))
        let two = one.carrying(schedule(last: 5, due: 6, reviews: 2, lapses: 2), lastGrade: .missed, to: key, calendar: calendar)
        #expect(two.entries[key] == SiteRecallState.Entry(intervalDays: 1, due: day(6), reviews: 6, lapses: 3, lastReviewed: day(5), lastGrade: .missed))
        #expect(SiteRecallState(storedValue: two.storedValue) == two)
        let new = MemorySchedule(memoryItemID: "n", dueAt: day(1), repetitionCount: 0, lapseCount: 0)
        #expect(two.carrying(new, lastGrade: .got, to: key, calendar: calendar) == two, "a card never reviewed carries nothing")
    }
}
