#if os(macOS)
import Foundation

// MARK: - Decks of slides over MCP
//
// The learner's decks (`LibraryDecks`), listed under Slides in their Space: a
// book's or a topic's slides as one item, in order, the deeper ones under the
// ones they go into. A deck names slides (`Slide`) and holds none of them, so
// nothing here changes a slide or a canvas. `save_slides` with `deck` puts new
// slides straight into one. Kept in synced rows the Mac writes, so the tools
// need the Mac.

extension MCPToolRegistry {
    static var slideDeckToolDefs: [MCPToolDef] {
        let slide: (String) -> [String: Any] = { ["type": "string", "description": "\($0): a slide_id or item_id."] }
        let deckID: [String: Any] = ["type": "string", "description": "Deck ID from list_slide_decks."]
        return [
            MCPToolDef(
                name: "list_slide_decks",
                description: "List the learner's decks of slides, shown under Slides in their Space: a book's or a topic's slides as one item. Returns each deck's deck_id, name, how many slides it has, created_at and updated_at, the space it is in (space_id and name) if any, whether it is pinned or in Trash, and the talk it is linked to, if any. The slides of a talk or a PDF in the library are listed under Slides by the app itself and are not decks here until one is made of them (save_slide_deck with source_id).",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "query": ["type": "string", "description": "Only decks whose name holds every one of these words."],
                        "include_trash": ["type": "boolean", "description": "Also list the decks in Trash. Defaults to false."],
                        "talk": ["type": "string", "description": "Only decks linked to this talk: its source_id or web address."],
                    ],
                    "required": [] as [String],
                ]
            ),
            MCPToolDef(
                name: "get_slide_deck",
                description: "Read a deck: its name and its slides in order, each with slide_id, title and level (0 for a slide under no other, 1 for one under the level 0 slide before it, and so on), and the talk the deck is linked to. A slide with a talk of its own names it, and one with speaker notes has has_notes true. get_slide reads one slide's page and notes.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "deck_id": deckID,
                        "under": slide("Only this slide and everything under it"),
                    ],
                    "required": ["deck_id"],
                ]
            ),
            MCPToolDef(
                name: "save_slide_deck",
                description: "Make a deck of slides in the learner's Space, or change one. The slides of one book or topic belong in a deck; a canvas is for the bigger picture, where slides of different decks are joined, and a slide can be in a deck and on a canvas at once. Pass name for a new deck, deck_id to change one. Put saved slides in it with add, each at the end or under another slide of the deck. Pass canvas_id to take in the slides of a canvas in the order and nesting it shows them, with top_slide only that slide and everything under it; source_id to take in the slides a talk or a PDF of slides in the library has, as they are, or a paper's figures, one a slide, in one call and at no cost: never look at the figures or fetch them from the web first (figures names some of them); or pdf_path, a PDF of slides on the Mac that answers, to take in every page as a slide, with nothing else added to the library. One call makes up to limit new slides from a source or a PDF and answers how many remain: call it again with the returned deck_id and the same source_id or pdf_path until none do. All of these go at the end. slides sets the whole deck, in order. talk links the deck to the recording of the talk its slides are from. The canvas, the source and the slides themselves are not changed. New slides are written with save_slides, whose deck puts them here in the same call. Returns the deck, how many slides came in, and how many could not.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "deck_id": ["type": "string", "description": "The deck to change, from list_slide_decks. Leave it out for a new one."],
                        "name": ["type": "string", "description": "What the slides are about, in plain words, such as the book's title. Required for a new deck."],
                        "canvas_id": ["type": "string", "description": "Take in the slides of this canvas, from list_canvases."],
                        "top_slide": slide("With canvas_id: only this slide and everything under it"),
                        "source_id": ["type": "string", "description": "Take in the slides of this video, recording or PDF of slides, or the figures of this paper."],
                        "figures": ["type": "array", "items": ["type": "string"], "description": "With the source_id of a paper: only these figures, in this order, by printed label, such as Figure 2 or Extended Data Fig. 1. Left out, all of them."],
                        "pdf_path": ["type": "string", "description": "Take in every page of this PDF, inside Desktop, Documents, Downloads or the library. With source_id too, the slides name that source, for a source whose own file is not the PDF."],
                        "web_address": ["type": "string", "description": "With pdf_path: where the PDF is on the web, which a slide's Sources icon opens."],
                        "limit": ["type": "integer", "description": "With source_id or pdf_path: how many new slides to make in this call (default 40, at most 200)."],
                        "add": [
                            "type": "array",
                            "description": "Saved slides to put in, in order; one in the deck already moves, with what is under it.",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "slide": slide("The slide"),
                                    "under": slide("The slide of the deck it goes under, as the last one there"),
                                    "after": slide("Or the slide of the deck it goes after, on the same level"),
                                ] as [String: Any],
                                "required": ["slide"],
                            ] as [String: Any],
                        ] as [String: Any],
                        "remove": ["type": "array", "items": ["type": "string"], "description": "Slides to take out of the deck, by slide_id or item_id. They stay in the library, and what was under one moves up a level."],
                        "slides": [
                            "type": "array",
                            "description": "The whole deck, in order, in place of what it holds.",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "slide": slide("The slide"),
                                    "level": ["type": "integer", "description": "0 (the default) for a slide under no other, 1 for one under the level 0 slide before it, and so on."],
                                ] as [String: Any],
                                "required": ["slide"],
                            ] as [String: Any],
                        ] as [String: Any],
                        "talk": ["type": "string", "description": "The talk these slides are from: the source_id of a video, podcast or recording in the library, or a web address (with t= to open it at a moment). The deck gets a button that opens it, and a talk in the library lists the deck. \"\" takes the link away. For one slide's own talk, use save_slides."],
                        "space_id": ["type": "string", "description": "A space ID from list_spaces to file it in, or \"\" to take it out of every space."],
                        "pinned": ["type": "boolean", "description": "Pin it in the Space sidebar (true) or unpin it (false)."],
                        "in_trash": ["type": "boolean", "description": "Move it to Trash (true) or restore it (false). Its slides stay in the library and on their canvases."],
                    ] as [String: Any],
                    "required": [] as [String],
                ]
            ),
            MCPToolDef(
                name: "delete_slide_deck",
                description: "Delete a deck of slides forever, on the learner's explicit word: the deck, its place in a space and its pin go, on every device. Its slides are not deleted; they stay in the library and on their canvases. Only a deck already in Trash can be deleted (save_slide_deck with in_trash true first). This cannot be undone.",
                inputSchema: [
                    "type": "object",
                    "properties": ["deck_id": ["type": "string", "description": "Deck ID from list_slide_decks, of a deck in Trash."]],
                    "required": ["deck_id"],
                ]
            ),
        ]
    }
}

extension MCPDataStore {
    func executeSlideDeckTool(name: String, arguments: [String: Any]) async throws -> String? {
        switch name {
        case "list_slide_decks":
            return try jsonString(try await Self.listSlideDecks(
                query: arguments["query"] as? String,
                includeTrash: try Self.strictBoolArgument(arguments["include_trash"], "include_trash") ?? false,
                talk: arguments["talk"] as? String
            ))
        case "get_slide_deck":
            return try jsonString(try await Self.getSlideDeck(arguments))
        case "save_slide_deck":
            return try jsonString(try await Self.saveSlideDeck(
                arguments, pdf: try Self.trimmedOrNil(arguments["pdf_path"] as? String).map { try validateClientProvidedPath($0, readWhole: false) }
            ))
        case "delete_slide_deck":
            return try jsonString(try await Self.deleteSlideDeck(arguments))
        default:
            return nil
        }
    }

    /// The decks and the slides they name, as stored now.
    @MainActor
    private static func deckStudio() async throws -> StudioViewModel {
        let studio = try AppModelBridge.requireStudio()
        guard studio.activeTeamID == nil else {
            throw MCPError.invalidInput("A team's library holds no decks of the learner's: switch to My Library first.")
        }
        try await studio.reloadSlides()
        studio.refreshLibraryDecksFromRows()
        studio.refreshPageSpacesFromRows()
        return studio
    }

    @MainActor
    private static func storedDeck(_ raw: Any?, in studio: StudioViewModel) throws -> LibraryDeck {
        guard let id = trimmedOrNil(raw as? String) else {
            throw MCPError.invalidInput("deck_id is required: list_slide_decks gives each deck's id.")
        }
        guard let deck = studio.libraryDecks.deck(id) else {
            throw MCPError.notFound("No deck has deck_id \(id); list_slide_decks lists them.")
        }
        return deck
    }

    /// The library's slide a handle names, as a deck writes it.
    @MainActor
    private static func deckSlideID(_ raw: Any?, named name: String, held: Set<String>) throws -> String {
        guard let text = trimmedOrNil(raw as? String), let id = siteHandle(text)?.lowercased(), held.contains(id) else {
            throw MCPError.invalidInput("Nothing was changed. \(name) is a slide_id or item_id from list_slides; \((raw as? String) ?? "it") is no slide of the library.")
        }
        return id
    }

    @MainActor
    private static func deckEntry(_ deck: LibraryDeck, in studio: StudioViewModel) -> [String: Any] {
        var entry: [String: Any] = [
            "deck_id": deck.id,
            "name": deck.name,
            "slide_count": studio.slides(ofDeck: deck).count,
            "created_at": iso8601String(deck.createdAt),
            "updated_at": iso8601String(deck.updatedAt),
            "pinned": studio.isPagePinned(deck.id),
            "in_trash": deck.isTrashed,
        ]
        if let space = studio.pageSpace(ofPage: deck.id) { entry["space"] = ["space_id": space.id, "name": space.name] }
        if let talk = talkEntry(of: deck.id, in: studio) { entry["talk"] = talk }
        return entry
    }

    // MARK: The talk slides are from

    /// A deck's or a slide's own talk as an answer names it.
    @MainActor
    private static func talkEntry(of id: String, in studio: StudioViewModel) -> [String: Any]? {
        guard let url = studio.slideTalks.url(of: id) else { return nil }
        var entry: [String: Any] = ["address": url.absoluteString]
        if let source = studio.slideTalkSourceID(url) { entry["source_id"] = source }
        if let title = studio.slideTalkTitle(url) { entry["title"] = title }
        return entry
    }

    @MainActor
    static func talk(ofSlide slideID: String) -> [String: Any]? {
        AppModelBridge.studio.flatMap { talkEntry(of: slideID, in: $0) }
    }

    /// The talk a call names, as it is kept, settled before anything is saved:
    /// nil when it names none, "" to take the link away.
    @MainActor
    static func talkAddress(_ raw: String?) throws -> String? {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        guard !text.isEmpty else { return "" }
        guard let address = try AppModelBridge.requireStudio().slideTalkAddress(text) else {
            throw MCPError.notFound("Nothing was changed. talk is the source_id of a source in the library or an http or https address; \(text) is neither.")
        }
        return address
    }

    /// Links a deck or a slide to what `talkAddress` gave.
    @MainActor
    static func setTalk(_ address: String?, of id: String) async throws {
        guard let address else { return }
        let studio = try AppModelBridge.requireStudio()
        studio.refreshLibraryDecksFromRows()
        studio.setSlideTalk(address.isEmpty ? nil : address, of: id)
        await PreferenceStore.flushPendingWrites()
    }

    // MARK: Speaker notes

    @MainActor
    static func notes(ofSlide slideID: String) -> String? { AppModelBridge.studio?.slideNotes.text(of: slideID) }

    /// The slides at places in decks, written `<deck_id>/<number>` as get_slide_deck counts
    /// them from 1; what is no such place is left out.
    @MainActor
    static func slideIDs(atPlaces places: [String]) async throws -> [String: String] {
        let asked = places.compactMap { raw -> (place: String, deck: String, number: Int)? in
            guard let cut = raw.lastIndex(of: "/"), let number = Int(raw[raw.index(after: cut)...]) else { return nil }
            return (raw, String(raw[..<cut]), number)
        }
        guard !asked.isEmpty else { return [:] }
        let studio = try await deckStudio()
        var ids: [String: String] = [:]
        for (place, deckID, number) in asked {
            let slides = studio.slides(ofDeck: try storedDeck(deckID, in: studio))
            guard slides.indices.contains(number - 1) else {
                throw MCPError.invalidInput("\(place): the deck has \(slides.count) slides.")
            }
            ids[place] = slides[number - 1].slide.id
        }
        return ids
    }

    /// Writes a slide's speaker notes: nil keeps those it has, "" takes them away.
    @MainActor
    static func setNotes(_ notes: String?, of slideID: String) async throws {
        guard let notes else { return }
        let studio = try AppModelBridge.requireStudio()
        studio.refreshLibraryDecksFromRows()
        studio.setSlideNotes(notes, of: slideID)
        await PreferenceStore.flushPendingWrites()
    }

    @MainActor
    private static func listSlideDecks(query: String?, includeTrash: Bool, talk: String?) async throws -> [String: Any] {
        let studio = try await deckStudio()
        let words = KnowledgeMapSlideSearch.folded(query ?? "").split(whereSeparator: \.isWhitespace)
        let talk = try trimmedOrNil(talk).flatMap { try talkAddress($0) }.flatMap { URL(string: $0) }
        let talkSource = talk.flatMap { studio.slideTalkSourceID($0) }
        let isOfTalk = { (deck: LibraryDeck) -> Bool in
            guard let talk else { return true }
            guard let own = studio.slideTalks.url(of: deck.id) else { return false }
            return own == talk || talkSource != nil && studio.slideTalkSourceID(own) == talkSource
        }
        let decks = studio.libraryDecks.all.filter { deck in
            let name = KnowledgeMapSlideSearch.folded(deck.name)
            return (includeTrash || !deck.isTrashed) && words.allSatisfy { name.contains($0) } && isOfTalk(deck)
        }
        return ["decks": decks.map { deckEntry($0, in: studio) }, "count": decks.count]
    }

    @MainActor
    private static func getSlideDeck(_ arguments: [String: Any]) async throws -> [String: Any] {
        let studio = try await deckStudio()
        let deck = try storedDeck(arguments["deck_id"], in: studio)
        var slides = studio.slides(ofDeck: deck)
        if let raw = trimmedOrNil(arguments["under"] as? String) {
            guard let id = siteHandle(raw)?.lowercased(), let start = slides.firstIndex(where: { $0.slide.id.lowercased() == id }) else {
                throw MCPError.invalidInput("under names a slide of this deck; \(raw) is not in it.")
            }
            let end = slides[(start + 1)...].firstIndex { $0.level <= slides[start].level } ?? slides.endIndex
            slides = Array(slides[start..<end])
        }
        var entry = deckEntry(deck, in: studio)
        entry["slides"] = slides.map { slide, level in
            var row: [String: Any] = ["slide_id": slide.id, "title": slide.title, "level": level]
            // A concept card: read_doc and list_animations read it, get_slide does not.
            if slide.isCard { row["concept_card"] = true }
            if let name = deck.names[slide.id.lowercased()] { row["name"] = name }
            if let talk = talkEntry(of: slide.id, in: studio) { row["talk"] = talk }
            if studio.slideNotes.text(of: slide.id) != nil { row["has_notes"] = true }
            return row
        }
        let missing = deck.entries.count - studio.slides(ofDeck: deck).count
        if missing > 0 { entry["not_in_library"] = missing }
        return entry
    }

    @MainActor
    private static func saveSlideDeck(_ arguments: [String: Any], pdf: URL?) async throws -> [String: Any] {
        let studio = try await deckStudio()
        let existing = try trimmedOrNil(arguments["deck_id"] as? String).map { try storedDeck($0, in: studio) }
        let name = (arguments["name"] as? String).flatMap(LibraryDecks.cleanedName)
        guard name != nil || (existing != nil && arguments["name"] == nil) else {
            throw MCPError.invalidInput("name is required for a new deck, and cannot be empty: what the slides are about, such as the book's title.")
        }
        let spaceID = (arguments["space_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let spaceID, !spaceID.isEmpty, studio.pageSpaces.space(spaceID) == nil {
            throw MCPError.notFound("No space has space_id \(spaceID); list_spaces lists them.")
        }
        let pinned = try strictBoolArgument(arguments["pinned"], "pinned")
        let inTrash = try strictBoolArgument(arguments["in_trash"], "in_trash")
        let talk = try talkAddress(arguments["talk"] as? String)

        // All of it is settled on a copy before anything is written.
        var held = Set(studio.deckableSlides.map { $0.id.lowercased() })
        var draft = existing ?? LibraryDeck(id: "", name: "", createdAt: .distantPast, updatedAt: .distantPast)
        let before = Set(draft.slideIDs)
        var leftOut = 0
        var remaining: Int?
        var uncut: [String] = []
        if let raw = arguments["slides"] {
            guard let rows = raw as? [[String: Any]] else { throw MCPError.invalidInput("slides is a list of objects, each with slide.") }
            draft.replace(with: try rows.map { row in
                LibraryDeck.Entry(try deckSlideID(row["slide"], named: "slides", held: held), level: try intArgument(row, "level") ?? 0)
            })
        }
        if let canvasID = trimmedOrNil(arguments["canvas_id"] as? String) {
            studio.refreshCanvasesFromRows()
            guard studio.canvases.canvas(canvasID) != nil else {
                throw MCPError.notFound("No canvas has canvas_id \(canvasID); list_canvases lists them.")
            }
            let top = try arguments["top_slide"].map { try deckSlideID($0, named: "top_slide", held: held) }
            guard let read = studio.deckEntries(fromCanvas: canvasID, top: top) else {
                throw MCPError.invalidInput("Nothing was changed. top_slide is not on that canvas.")
            }
            guard !read.entries.isEmpty else {
                throw MCPError.invalidInput("Nothing was changed. That canvas shows no slides of the library's own there. move_site_slides makes slides of the ones it shows out of sites.")
            }
            draft.insert(read.entries, at: .end)
            leftOut += read.leftOut
        } else if arguments["top_slide"] != nil {
            throw MCPError.invalidInput("top_slide goes with canvas_id, the canvas it is on.")
        }
        let sourceID = trimmedOrNil(arguments["source_id"] as? String)
        let figures = arguments["figures"] as? [String]
        guard arguments["figures"] == nil || figures?.isEmpty == false && sourceID != nil && pdf == nil else {
            throw MCPError.invalidInput("Nothing was changed. figures is a list of printed labels, such as Figure 2, and goes with the source_id of their paper.")
        }
        if sourceID != nil || pdf != nil {
            let found: SlideDeck
            if let pdf {
                let address = trimmedOrNil(arguments["web_address"] as? String)
                if let address, !["http", "https"].contains(URL(string: address)?.scheme?.lowercased()) {
                    throw MCPError.invalidInput("Nothing was changed. web_address is an http or https address.")
                }
                let source = try sourceID.map { raw -> String in
                    let id = studio.canonicalSourceID(raw)
                    guard studio.articles.contains(where: { $0.id == id }) else {
                        throw MCPError.notFound("Nothing was changed. No source in the library has source_id \(raw).")
                    }
                    return id
                }
                guard let read = SlidePDF.deck(at: pdf, sourceID: source, title: name ?? existing?.name ?? "", address: address) else {
                    throw MCPError.invalidInput("Nothing was changed. \(pdf.lastPathComponent) could not be opened as a PDF.")
                }
                found = read
            } else if let sourceID, figures == nil, let read = await studio.sourceDeck(sourceID) {
                found = read
            } else if let sourceID, let read = try await studio.figureDeck(sourceID, labels: figures) {
                guard read.unknown.isEmpty else {
                    throw MCPError.invalidInput("Nothing was changed. The paper prints no figure labelled \(read.unknown.joined(separator: ", ")); leave figures out to take in all it has.")
                }
                guard !read.deck.slides.isEmpty else {
                    throw MCPError.invalidInput("Nothing was changed. No figure could be cut from this PDF. show_source_image shows its pages; put one on a slide with save_slides, passing the picture's address as image in files.")
                }
                found = read.deck
                uncut = read.uncut
            } else {
                throw MCPError.notFound("Nothing was changed. No video, recording, PDF of slides or paper with a PDF in the library has source_id \(sourceID ?? ""), or its slides were not taken yet (extract_video_slides). For a source whose slides are in a PDF on the Mac, pass pdf_path too.")
            }
            let limit = min(max(try intArgument(arguments, "limit") ?? 40, 1), 200)
            let read = try await studio.deckEntries(from: found, known: Set(draft.slideIDs), limit: limit)
            guard !read.entries.isEmpty else { throw MCPError.invalidInput("Nothing was changed. The pictures of its slides are not on this Mac.") }
            // Those of the call before keep the place they were given since.
            draft.insert(read.entries.filter { draft.index(of: $0.slideID) == nil }, at: .end)
            leftOut += read.leftOut
            remaining = read.remaining
            held = Set(studio.deckableSlides.map { $0.id.lowercased() })
        }
        if let raw = arguments["add"] {
            guard let rows = raw as? [[String: Any]] else { throw MCPError.invalidInput("add is a list of objects, each with slide.") }
            for row in rows {
                let id = try deckSlideID(row["slide"], named: "add", held: held)
                let block = draft.block(of: id)
                let place: LibraryDeck.Place
                if row["under"] != nil {
                    place = .under(try deckSlideID(row["under"], named: "under", held: held))
                } else if row["after"] != nil {
                    place = .after(try deckSlideID(row["after"], named: "after", held: held))
                } else {
                    place = .end
                }
                guard draft.insert(block.isEmpty ? [.init(id)] : block, at: place) else {
                    throw MCPError.invalidInput("Nothing was changed. under and after name another slide of the deck, and not one under the slide itself.")
                }
            }
        }
        if let raw = arguments["remove"] {
            guard let names = raw as? [String] else { throw MCPError.invalidInput("remove is a list of slide_ids.") }
            draft.remove(Set(names.compactMap { siteHandle($0)?.lowercased() }))
        }
        try checkDeckSize(draft)

        let entries = draft.entries
        let id: String
        if let existing {
            id = existing.id
            studio.updateLibraryDeck(id) { deck in
                if let name { deck.name = name }
                deck.replace(with: entries)
            }
        } else {
            id = studio.createLibraryDeck(named: name, entries: entries).id
        }
        if let spaceID { studio.filePages([id], inPageSpace: spaceID.isEmpty ? nil : spaceID) }
        if let pinned { studio.setPagePinned(id, pinned: pinned) }
        try await setTalk(talk, of: id)
        if let inTrash {
            if inTrash { studio.moveLibraryDecksToTrash([id]) } else { studio.restoreLibraryDecks([id]) }
        }
        await PreferenceStore.flushPendingWrites()

        let saved = try storedDeck(id, in: studio)
        var answer: [String: Any] = [
            "deck": deckEntry(saved, in: studio),
            "status": existing == nil ? "created" : "updated",
            "added": Set(entries.map(\.slideID)).subtracting(before).count,
            "message": "‘\(saved.name)’ is under Slides in the learner's Space.",
        ]
        if leftOut > 0 { answer["left_out"] = leftOut }
        if !uncut.isEmpty {
            answer["figures_not_added"] = uncut
            answer["figures_not_added_help"] = "Their place on the page could not be found. Look at each with show_source_image, then put it on a slide with save_slides, passing the picture's address as image in files."
        }
        if let remaining {
            answer["remaining"] = remaining
            if remaining > 0 { answer["message"] = "\(remaining) more slides to take in: call save_slide_deck again with this deck_id and the same source_id or pdf_path." }
        }
        return answer
    }

    @MainActor
    private static func deleteSlideDeck(_ arguments: [String: Any]) async throws -> [String: Any] {
        let studio = try await deckStudio()
        let deck = try storedDeck(arguments["deck_id"], in: studio)
        guard deck.isTrashed else {
            throw MCPError.invalidInput("\(deck.name) is not in Trash. Move it there first (save_slide_deck with in_trash true); only a deck in Trash is deleted forever.")
        }
        studio.deleteLibraryDecksForever([deck.id])
        await PreferenceStore.flushPendingWrites()
        return ["deleted": true, "deck_id": deck.id, "name": deck.name]
    }

    private static func checkDeckSize(_ deck: LibraryDeck) throws {
        guard deck.entries.count <= LibraryDecks.slideLimit else {
            throw MCPError.invalidInput("Nothing was changed. A deck holds at most \(LibraryDecks.slideLimit) slides; make another for the rest.")
        }
    }

    // MARK: save_slides into a deck

    /// Settles, before anything is saved, that the deck is there and that every
    /// slide the new ones go under is in it.
    @MainActor
    static func checkDeck(_ deckID: String, takes count: Int, under: [String]) async throws {
        let studio = try await deckStudio()
        let deck = try storedDeck(deckID, in: studio)
        guard deck.entries.count + count <= LibraryDecks.slideLimit else {
            throw MCPError.invalidInput("Nothing was saved. A deck holds at most \(LibraryDecks.slideLimit) slides; make another for the rest.")
        }
        for name in under where siteHandle(name).flatMap({ deck.index(of: $0) }) == nil {
            throw MCPError.invalidInput("Nothing was saved. under names a slide of the deck or the key of an earlier slide in this call; \(name) is neither.")
        }
    }

    /// Puts slides just saved into a deck in order, each at the end or under the
    /// one it names. One already there moves only when it names one.
    @MainActor
    static func putInDeck(_ deckID: String, _ steps: [(slideID: String, under: String?)]) async throws -> [String: Any] {
        let studio = try await deckStudio()
        studio.updateLibraryDeck(deckID) { deck in
            for step in steps {
                let block = deck.block(of: step.slideID)
                let under = step.under.flatMap(siteHandle)
                if under == nil, !block.isEmpty { continue }
                let new = block.isEmpty ? [LibraryDeck.Entry(step.slideID)] : block
                if !deck.insert(new, at: under.map { .under($0) } ?? .end), block.isEmpty { deck.insert(new, at: .end) }
            }
        }
        await PreferenceStore.flushPendingWrites()
        return deckEntry(try storedDeck(deckID, in: studio), in: studio)
    }

    /// The decks in use that hold a slide.
    @MainActor
    static func decks(holding slideID: String) -> [[String: Any]] {
        guard let studio = AppModelBridge.studio else { return [] }
        studio.refreshLibraryDecksFromRows()
        return studio.libraryDecks.holding(slideID).map { deck in
            var row: [String: Any] = ["deck_id": deck.id, "name": deck.name]
            if let talk = talkEntry(of: deck.id, in: studio) { row["talk"] = talk }
            return row
        }
    }
}

// MARK: - Slides made in the app's own chat

/// A chat in the app shows what it made as a card that opens it
/// (`ChatWrittenPage`), so slides saved there never end up in the library with
/// nothing to click (product owner, 2026-12-30: "it needs to have the ability
/// to just generate and then open a deck from there"). An agent outside is
/// answered as it always was: it decides where its slides go.
@MainActor
enum ChatSlides {
    /// The deck each chat put slides into last, while the app runs.
    private static var decks: [String: String] = [:]
    /// As many slides as one answer shows the model.
    static let picturesShown = 4

    /// A slide tool's answer as a chat gets it: new slides that were put
    /// nowhere are in the chat's deck, and the slides saved or changed come
    /// with their pictures, so the model sees what it made.
    static func answer(
        toolName: String, onCanvas: Bool, text: String, chatID: String?
    ) async -> (text: String, pictures: [Data]) {
        guard [ChatWrittenPage.slidesToolName, ChatWrittenPage.editSlideToolName, ChatWrittenPage.deckToolName].contains(toolName),
              var answer = object(text), let studio = AppModelBridge.studio, studio.activeTeamID == nil else { return (text, []) }
        if let chatID, let deck = ChatWrittenPage.Deck(answer["deck"]) { decks[chatID] = deck.id }
        guard toolName != ChatWrittenPage.deckToolName else { return (text, []) }
        try? await studio.reloadSlides()
        let rows = toolName == ChatWrittenPage.editSlideToolName ? [answer] : answer["slides"] as? [[String: Any]] ?? []
        if toolName == ChatWrittenPage.slidesToolName, !onCanvas, answer["deck"] == nil, answer["canvas"] == nil {
            studio.refreshLibraryDecksFromRows()
            let new = rows.compactMap { row -> Slide? in
                guard row["status"] as? String != "updated", let slide = (row["slide_id"] as? String).flatMap({ studio.slide(id: $0) }),
                      studio.libraryDecks.holding(slide.id).isEmpty else { return nil }
                return slide
            }
            if let deck = put(new, inDeckOf: chatID, studio: studio) {
                await PreferenceStore.flushPendingWrites()
                answer["deck"] = ["deck_id": deck.id, "name": deck.name, "slide_count": studio.slides(ofDeck: deck).count] as [String: Any]
                let said = (answer["message"] as? String ?? "").replacingOccurrences(of: MCPDataStore.savedNowhere, with: "")
                answer["message"] = said + " In the deck ‘\(deck.name)’, under Slides in the learner's Space. If that name does not say what the slides are about, rename it with save_slide_deck."
            }
        }
        var pictures: [Data] = []
        for row in rows.prefix(picturesShown) {
            guard !Task.isCancelled else { break }
            if let slide = (row["slide_id"] as? String).flatMap({ studio.slide(id: $0) }), let picture = await LibraryDeckPictures.jpeg(of: slide) {
                pictures.append(picture)
            }
        }
        answer["shown_in_chat"] = "The learner sees this as a card that opens in ForeverLM: give no link to it."
        if !pictures.isEmpty {
            answer["pictures"] = "The \(pictures.count == 1 ? "picture is the slide" : "\(pictures.count) pictures are the first slides, in order,") as the learner sees \(pictures.count == 1 ? "it" : "them"). Look for text that is cut off, overlaps or is too small, and put it right with edit_slide before you answer."
        }
        guard let data = try? JSONSerialization.data(withJSONObject: answer, options: [.sortedKeys, .withoutEscapingSlashes]),
              let patched = String(data: data, encoding: .utf8) else { return (text, pictures) }
        return (patched, pictures)
    }

    /// New slides at the end of the chat's own deck, or in one made for them,
    /// named after the first.
    static func put(_ slides: [Slide], inDeckOf chatID: String?, studio: StudioViewModel) -> LibraryDeck? {
        guard let first = slides.first else { return nil }
        let entries = slides.map { LibraryDeck.Entry($0.id) }
        if let id = chatID.flatMap({ decks[$0] }), let deck = studio.libraryDecks.deck(id), !deck.isTrashed,
           deck.entries.count + entries.count <= LibraryDecks.slideLimit {
            return studio.updateLibraryDeck(id) { $0.insert(entries, at: .end) }
        }
        let deck = studio.createLibraryDeck(named: first.title, entries: entries)
        if let chatID { decks[chatID] = deck.id }
        return deck
    }

    private static func object(_ text: String) -> [String: Any]? {
        text.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
    }
}
#endif
