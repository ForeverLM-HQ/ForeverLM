#if os(macOS)
import Foundation

// MARK: - Slides over MCP
//
// A slide is an item of its own (`Slide`): saved, listed, read, changed and
// deleted here, and put on the open canvas or under another slide in the same
// call. `move_site_slides` makes slides of the ones a canvas still shows out
// of sites; the sites are not changed.

extension MCPToolRegistry {
    /// Those that set slides down on a canvas or change its slides, so they
    /// run at the caller's desk (MCPTools+CanvasAgents.swift).
    static let canvasSlideToolNames: Set<String> = ["save_slides", "move_site_slides"]

    /// Whether a call only saves slides in the library. It needs no canvas, so
    /// none is asked for, and one that is gone refuses nothing.
    static func savesSlidesOffCanvas(_ tool: String, _ arguments: [String: Any]) -> Bool {
        guard tool == "save_slides", arguments["on_canvas"] as? Bool != true else { return false }
        if (arguments["deck"] as? String)?.isEmpty == false { return true }
        let slides = arguments["slides"] as? [[String: Any]] ?? []
        return !slides.contains { ($0["under"] as? String)?.isEmpty == false }
    }

    static var slideToolDefs: [MCPToolDef] {
        let slideArgument: [String: Any] = [
            "type": "string",
            "description": "The slide: its slide_id, or its card on a canvas (slide:<slide_id>).",
        ]
        let fileList: (String) -> [String: Any] = { description in
            [
                "type": "array",
                "description": description,
                "items": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "The file's path beside the slide's page, such as deck.css or images/map.jpg."],
                        "content": ["type": "string", "description": "The file's text. Pass exactly one of content, content_base64 and image."],
                        "content_base64": ["type": "string", "description": "The file's bytes as base64, for a picture or font (at most 2 MB)."],
                        "image": ["type": "string", "description": "The address of a picture ForeverLM has shown (foreverlm://image/..., as show_source_image, inspect_paper_figure and generate_image return it), in place of content: ForeverLM puts the picture itself in the file, sharp enough for a full screen. Never download or re-encode a library picture."],
                    ],
                    "required": ["path"],
                ] as [String: Any],
            ]
        }
        return [
            MCPToolDef(
                name: "save_slides",
                description: "Save slides in ForeverLM, or change ones saved before. A slide is kept in the learner's library, syncs through their own iCloud and is shown in a deck, on a canvas, or both. It is written in HTML, so it can be clicked and can move: pass title and html, either the slide's own markup (ForeverLM wraps it in a 16:9 page) or a whole page that holds exactly one element with an id and data-canvas=\"<title>\". files are the style sheets, scripts and pictures its page loads by relative path; shared_files are added to every slide of the call, so a deck shares one style without sending it again for each. A picture from the library goes in as a file with image, its foreverlm://image address; to put a paper's figures on slides as they are, all in one call, use save_slide_deck with the paper's source_id. \(Prompts.slideRule) The slides of one book or topic belong in a deck of their own, under Slides in the learner's Space: pass deck, the deck_id from save_slide_deck or list_slide_decks, and the new slides go into it in order; no canvas is needed. Pass on_canvas true instead to put them on the open canvas, together where there is room, when the learner asks for them there. under puts one below another slide: the slide_id or item_id of a slide already in the deck (or, without deck, on the open canvas), or the key of an earlier slide in the same call, so a slide and its deeper slides are saved in one call. Leave all three out to only save the slides. For many slides at once, write them to a folder on the Mac that answers and pass folder instead of slides: it holds slides.json, {\"shared\": \"shared\", \"slides\": [{\"key\", \"title\", \"folder\", \"sources\", \"notes\", \"under\"}]}, where each slide's folder holds its index.html and what that loads, shared (optional) names a folder whose files every slide gets, key is that slide's own name and under the key of an earlier one, used with deck or on_canvas; an entry with slide, a slide_id or item_id, changes that saved slide where it is, its folder replacing all its files. An entry with only key, slide and notes writes that slide's speaker notes; there slide can also be its place in a deck, deck_id/number, counted from 1, and keep_notes true leaves a slide that has notes as it is. One call saves up to limit of them in order and answers how many remain; call it again with the same folder until none do. The keys already saved are kept in slides.saved.json there and are skipped. To change a slide, pass slide and only what changes: its other files are kept, remove_files drops named ones. For one part of it, edit_slide is shorter. Returns each slide's slide_id and item_id (its card on a canvas).",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "slides": [
                            "type": "array",
                            "minItems": 1,
                            "maxItems": MCPDataStore.maxSlidesPerCall,
                            "description": "The slides, in order.",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "slide": ["type": "string", "description": "To change a saved slide: its slide_id or item_id. Leave it out for a new one."],
                                    "title": ["type": "string", "description": "What the slide shows, in plain words. Required for a new slide."],
                                    "html": ["type": "string", "description": "The slide's markup, or its whole page. Required for a new slide, unless files has an index.html."],
                                    "files": fileList("Files only this slide loads."),
                                    "remove_files": ["type": "array", "items": ["type": "string"], "description": "Stored files of a saved slide to drop."],
                                    "sources": ["type": "array", "items": ["type": "string"], "description": "The library sources it is drawn from, by id. A source its page links is added by itself."],
                                    "talk": ["type": "string", "description": "The talk this one slide is from, when its deck's talk (save_slide_deck) is not the one: a source_id, or a web address, with t= to open it at a moment. \"\" takes the link away."],
                                    "notes": ["type": "string", "description": "What the speaker says while this slide is shown, as plain text with a line break between paragraphs: when the learner asks for speaker notes. They are kept with the slide and never drawn on it; the app shows them under the slide when asked, and they go into the notes of an exported PowerPoint file. \"\" takes them away. To write notes for a saved slide, pass only slide and notes. When the library has a recording of the talk a slide is from, write what was said over that slide: its points, with the talk's name and the time above them, and never over notes that are there."],
                                    "key": ["type": "string", "description": "A name for this slide within the call, for the under of a later one."],
                                    "under": ["type": "string", "description": "The slide it goes under in the deck, or without deck on the open canvas: a slide_id or item_id there, or the key of an earlier slide in this call."],
                                ] as [String: Any],
                            ] as [String: Any],
                        ] as [String: Any],
                        "shared_files": fileList("Files every slide of the call loads."),
                        "folder": ["type": "string", "description": "Instead of slides: a folder on the Mac that answers, inside Desktop, Documents, Downloads or the library, that holds slides.json and a folder for each slide."],
                        "limit": ["type": "integer", "description": "With folder: how many to save in this call (default 100, at most 200)."],
                        "deck": ["type": "string", "description": "The deck the new slides go into: a deck_id from save_slide_deck or list_slide_decks. Not with on_canvas."],
                        "on_canvas": ["type": "boolean", "description": "Put the new slides on the open canvas. Default false; without deck, a slide with under is put there anyway."],
                    ] as [String: Any],
                    "required": [] as [String],
                ]
            ),
            MCPToolDef(
                name: "list_slides",
                description: "List the slides in the library, the one changed last first: slide_id, item_id (its card on a canvas), title and source ids. Slides are not listed by list_docs or under Sites. The cards of a card story are parts of their story: get_card_story lists those.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "query": ["type": "string", "description": "Only slides whose title holds every one of these words."],
                        "source_id": ["type": "string", "description": "Only slides drawn from this source."],
                        "limit": ["type": "integer", "description": "At most this many (default 100, at most 500)."],
                        "offset": ["type": "integer", "description": "Skip this many, for the next part of a long list."],
                    ],
                    "required": [] as [String],
                ]
            ),
            MCPToolDef(
                name: "get_slide",
                description: "Read one slide: its title, sources, speaker notes, the talk it is linked to, page (html), the paths of its other files, and the decks and canvases that hold it. Pass path to read one of the other files. Read a slide already in the deck before making another, so they look and work the same.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "slide": slideArgument,
                        "path": ["type": "string", "description": "Optional: one of its files, such as deck.css."],
                    ],
                    "required": ["slide"],
                ]
            ),
            MCPToolDef(
                name: "edit_slide",
                description: "Change part of a slide in place. Each edit names its place by element_id, the id of an element whose whole source is replaced, or by find, a piece of the file's own text exactly as get_slide returns it; each must be found exactly once, and all edits are made or none. Everything else on the slide is kept, and it redraws where it is shown. The files as they stood are kept as a version on this Mac: restore_site_version with the slide_id undoes the change. \(Prompts.oneSlideRule) For its title, sources or speaker notes, use save_slides.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "slide": slideArgument,
                        "path": ["type": "string", "description": "Optional: the file to change. Defaults to the slide's page."],
                        "edits": [
                            "type": "array",
                            "minItems": 1,
                            "maxItems": MCPDataStore.maxSiteFileEdits,
                            "description": "The changes, applied in order. Each has replace and exactly one of element_id or find.",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "element_id": ["type": "string", "description": "The id of the element to replace whole."],
                                    "find": ["type": "string", "description": "A piece of the file's own text, occurring once."],
                                    "replace": ["type": "string", "description": "What takes its place. An empty string removes it."],
                                ],
                                "required": ["replace"],
                            ] as [String: Any],
                        ] as [String: Any],
                    ],
                    "required": ["slide", "edits"],
                ]
            ),
            MCPToolDef(
                name: "delete_slide",
                description: "Delete a slide from the library for good, on the learner's word: it goes from every deck and canvas that holds it. To only take it out of a deck, use save_slide_deck with remove; off a canvas, take_off_canvas.",
                inputSchema: [
                    "type": "object",
                    "properties": ["slide": slideArgument],
                    "required": ["slide"],
                ]
            ),
            MCPToolDef(
                name: "move_site_slides",
                description: "Turn the slides the open canvas shows out of sites into slides of their own, each exactly where it is, with the slides under it, its cover, size and arrows, and its review schedule. By default nothing is changed: the answer says how many there are, how large they get, which link to other pages of their site, and which cannot be moved. With apply true, on the learner's word, at most limit of them are moved: the canvas is kept as a version first, and the move is one step of undo_canvas. The sites are not changed. Call it again while remaining is above 0.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "item_ids": ["type": "array", "items": ["type": "string"], "description": "Only these cards (figure:…). Left out, every slide of a site on the canvas."],
                        "apply": ["type": "boolean", "description": "Move them. Default false: only report."],
                        "limit": ["type": "integer", "description": "How many to move in this call (default 40, at most 100)."],
                    ],
                    "required": [] as [String],
                ]
            ),
        ]
    }
}

extension MCPDataStore {
    static let maxSlidesPerCall = 40

    func executeSlideTool(name: String, arguments: [String: Any]) async throws -> String? {
        switch name {
        case "save_slides":
            let deck = Self.trimmedOrNil(arguments["deck"] as? String)
            guard deck == nil || arguments["on_canvas"] as? Bool != true else {
                throw MCPError.invalidInput("Pass deck or on_canvas, not both; place_on_canvas puts a deck's slide on a canvas too.")
            }
            if let folder = Self.trimmedOrNil(arguments["folder"] as? String) {
                guard arguments["slides"] == nil, arguments["shared_files"] == nil else {
                    throw MCPError.invalidInput("Pass the slides one way: a folder, or slides with their files.")
                }
                return try await saveSlides(
                    inFolder: try validateClientProvidedPath(folder),
                    onCanvas: try Self.strictBoolArgument(arguments["on_canvas"], "on_canvas") ?? false, deck: deck,
                    limit: try Self.intArgument(arguments, "limit")
                )
            }
            return try await saveSlides(
                arguments["slides"] as? [Any], sharedFiles: arguments["shared_files"] as? [Any],
                onCanvas: try Self.strictBoolArgument(arguments["on_canvas"], "on_canvas") ?? false, deck: deck
            )
        case "list_slides":
            return try await listSlides(
                query: arguments["query"] as? String, sourceID: arguments["source_id"] as? String,
                limit: try Self.intArgument(arguments, "limit"), offset: try Self.intArgument(arguments, "offset")
            )
        case "get_slide":
            return try await getSlide(arguments["slide"] as? String, path: arguments["path"] as? String)
        case "edit_slide":
            let slide = try await librarySlide(arguments["slide"] as? String)
            return try await editSiteFile(site: slide.id, path: arguments["path"] as? String, edits: arguments["edits"] as? [Any])
        case "delete_slide":
            return try await deleteSlide(arguments["slide"] as? String)
        case "move_site_slides":
            return try jsonString(try await moveSiteSlides(
                itemIDs: arguments["item_ids"] as? [String] ?? [],
                apply: try Self.strictBoolArgument(arguments["apply"], "apply") ?? false,
                limit: try Self.intArgument(arguments, "limit")
            ))
        default:
            return nil
        }
    }

    /// The slide a handle names: its id, its card (`slide:<id>`) or its address.
    func librarySlide(_ raw: String?) async throws -> Slide {
        guard let id = Self.trimmedOrNil(raw).flatMap(Self.siteHandle)?.lowercased() else {
            throw MCPError.invalidInput("slide is required: a slide_id from save_slides or list_slides.")
        }
        guard let slide = try await notebookFileStorage.loadSlides().first(where: { $0.id.lowercased() == id }) else {
            throw MCPError.notFound("No slide of yours is \(raw ?? ""). list_slides gives them; a slide still kept on a site is read with read_site_file.")
        }
        return slide
    }

    // MARK: save_slides

    /// One slide of a call, read and checked, before anything is saved.
    private struct SlideDraft {
        var existing: Slide?
        var title: String
        var files: [SiteFile]
        /// Nil keeps the sources a saved slide has.
        var sources: [String]?
        var key: String?
        var under: String?
        /// Nil keeps the talk a saved slide has; "" takes it away.
        var talk: String?
        /// Nil keeps the speaker notes a saved slide has; "" takes them away.
        var notes: String?
        /// False when a call names nothing of the slide's own page, title or
        /// sources: its files are not written again.
        var changesSlide = true
    }

    func saveSlides(_ rawSlides: [Any]?, sharedFiles: [Any]?, onCanvas: Bool, deck: String? = nil) async throws -> String {
        guard let rawSlides, !rawSlides.isEmpty else {
            throw MCPError.invalidInput("slides is required: a list of slides, each with a title and html.")
        }
        guard rawSlides.count <= Self.maxSlidesPerCall else {
            throw MCPError.invalidInput("At most \(Self.maxSlidesPerCall) slides in one call; save the rest in another.")
        }
        let shared = try await slideFiles(html: nil, files: sharedFiles)
        guard !shared.contains(where: { $0.path == LocalSite.entryFile }) else {
            throw MCPError.invalidInput("shared_files cannot hold an \(LocalSite.entryFile): each slide has its own page.")
        }
        var drafts: [SlideDraft] = []
        for (index, raw) in rawSlides.enumerated() {
            guard let fields = raw as? [String: Any] else { throw MCPError.invalidInput("slides[\(index)] must be an object.") }
            do {
                let draft = try await slideDraft(fields, shared: shared)
                if let key = draft.key, drafts.contains(where: { $0.key == key }) {
                    throw MCPError.invalidInput("the key \(key) is used twice.")
                }
                drafts.append(draft)
            } catch {
                throw MCPError.invalidInput("Nothing was saved. slides[\(index)]: \(error.localizedDescription)")
            }
        }
        // Where each goes is settled before anything is saved.
        let places = deck == nil && (onCanvas || drafts.contains { $0.under != nil })
        var keys: Set<String> = []
        var outside: [String] = []
        for draft in drafts {
            if let under = draft.under, !keys.contains(under) { outside.append(under) }
            if let key = draft.key { keys.insert(key) }
        }
        if places { try await Self.checkSlideCanvas(under: outside) }
        if let deck { try await Self.checkDeck(deck, takes: drafts.filter { $0.existing == nil }.count, under: outside) }

        var saved: [(draft: SlideDraft, slide: ArtifactRecord, files: [SiteFile], unresolved: [String])] = []
        for draft in drafts {
            do {
                let slide = try await saveSlide(draft)
                saved.append((draft, slide.record, slide.files, slide.unresolved))
            } catch {
                guard !saved.isEmpty else { throw error }
                throw MCPError.invalidInput("‘\(draft.title)’ was not saved: \(error.localizedDescription) The slides before it were: \(saved.map(\.slide.id).joined(separator: ", ")).")
            }
        }

        var payload: [String: Any] = ["slides": saved.map { entry -> [String: Any] in
            var row = Self.slideRow(id: entry.slide.id, title: entry.slide.title, sourceIDs: entry.slide.sourceIDs)
            row["status"] = entry.draft.existing == nil ? "created" : "updated"
            row["open_url"] = ConceptCardLink.address(entry.slide.id)
            row["files"] = entry.files.count
            if let key = entry.draft.key { row["key"] = key }
            if !entry.unresolved.isEmpty { row["unresolved_sources"] = entry.unresolved }
            return row
        }]
        var message = "Saved \(saved.count) slide\(saved.count == 1 ? "" : "s")."
        if let deck {
            let refs = Dictionary(saved.compactMap { entry in entry.draft.key.map { ($0, entry.slide.id) } }, uniquingKeysWith: { first, _ in first })
            do {
                payload["deck"] = try await Self.putInDeck(deck, saved.map { entry in (slideID: entry.slide.id, under: entry.draft.under.map { refs[$0] ?? $0 }) })
                message += " In the deck, under Slides in the learner's Space."
            } catch {
                message += " They are in the library, but not in the deck: \(error.localizedDescription) Put them there with save_slide_deck."
            }
        } else if places {
            let refs = Dictionary(saved.compactMap { entry in entry.draft.key.map { ($0, KnowledgeMap.slideRef(entry.slide.id)) } }, uniquingKeysWith: { first, _ in first })
            let steps = saved.compactMap { entry -> (ref: String, under: String?)? in
                guard onCanvas && entry.draft.existing == nil || entry.draft.under != nil else { return nil }
                return (KnowledgeMap.slideRef(entry.slide.id), entry.draft.under.map { refs[$0] ?? $0 })
            }
            do {
                payload["canvas"] = try await Self.placeSlides(steps)
                message += " On the open canvas; undo_canvas takes them off it."
            } catch {
                message += " They are in the library, but not on the canvas: \(error.localizedDescription) Put them there with place_on_canvas or canvas_region."
            }
        } else {
            message += Self.savedNowhere
        }
        // Each slide with its link on every canvas that holds it now, a slide
        // saved again included.
        if var rows = payload["slides"] as? [[String: Any]] {
            for index in rows.indices {
                let canvases = await Self.canvases(holding: saved[index].slide.id)
                if !canvases.isEmpty { rows[index]["canvases"] = canvases }
            }
            if rows.contains(where: { $0["canvases"] != nil }) {
                payload["slides"] = rows
                message += " Give the learner a slide's link on its canvas (canvases, link), which opens the canvas at that slide, not its open_url."
            }
        }
        payload["slide_rule"] = Prompts.oneSlideRule
        let findings = saved.flatMap { entry -> [SlideCheck.Finding] in
            SlideCheck.findings(in: entry.files).map { SlideCheck.Finding(path: "‘\(entry.slide.title)’ \($0.path)", signs: $0.signs) }
        }
        if !findings.isEmpty {
            payload["slide_check"] = findings.prefix(12).map { ["path": $0.path, "found": $0.signs.joined(separator: ", ")] }
            message += " " + SlideCheck.sentence(findings)
        }
        payload["message"] = message
        return try jsonString(payload)
    }

    static let savedNowhere = " In no deck and on no canvas: save_slide_deck puts them in a deck, place_on_canvas on a canvas."

    // MARK: A folder of slides

    /// The list a folder of slides carries, and the file that says which of
    /// them are saved, so a call goes on where the one before it stopped.
    static let slideListFile = "slides.json", savedSlidesFile = "slides.saved.json"

    private struct SlideList: Decodable {
        struct Entry: Decodable {
            let key: String
            var title: String?
            /// Nil for an entry that only writes the notes of a saved slide.
            var folder: String?
            var sources: [String]?
            var notes: String?
            /// Leaves a slide that has notes the ones it has.
            var keep_notes: Bool?
            var under: String?
            /// A slide saved before, which the folder's page and files replace:
            /// its id, or its place in a deck, `<deck_id>/<number>`.
            var slide: String?
        }

        var shared: String?
        let slides: [Entry]
    }

    /// Saves the next slides of a folder on this Mac, up to `limit`, each
    /// noted as saved at once.
    func saveSlides(inFolder folder: URL, onCanvas: Bool, deck: String? = nil, limit rawLimit: Int?) async throws -> String {
        let limit = min(max(rawLimit ?? 100, 1), 200)
        let list: SlideList
        do {
            list = try JSONDecoder().decode(SlideList.self, from: Data(contentsOf: folder.appendingPathComponent(Self.slideListFile)))
        } catch {
            throw MCPError.invalidInput("\(folder.path) needs a \(Self.slideListFile) with slides, each with key, title and folder, or key, slide and notes: \(error.localizedDescription)")
        }
        var earlier: Set<String> = []
        for entry in list.slides {
            guard !entry.key.isEmpty, !earlier.contains(entry.key) else {
                throw MCPError.invalidInput("Nothing was saved. Every slide needs a key of its own; ‘\(entry.key)’ is empty or used twice.")
            }
            if let under = entry.under, !earlier.contains(under) {
                throw MCPError.invalidInput("Nothing was saved. \(entry.key) goes under \(under), which is not the key of a slide before it.")
            }
            earlier.insert(entry.key)
        }

        let savedFile = folder.appendingPathComponent(Self.savedSlidesFile)
        var ids: [String: String] = [:]
        if FileManager.default.fileExists(atPath: savedFile.path) {
            do { ids = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: savedFile)) } catch {
                throw MCPError.invalidInput("Nothing was saved: \(savedFile.path), which says what is saved already, could not be read: \(error.localizedDescription)")
            }
        }
        // One deleted from the library since is saved again.
        let library = try await notebookFileStorage.loadSlides()
        let stored = Set(library.map(\.id))
        ids = ids.filter { stored.contains($0.value) }

        let waiting = list.slides.filter { ids[$0.key] == nil }
        let batch = Array(waiting.prefix(limit))
        guard !batch.isEmpty else {
            return try jsonString(["saved": 0, "remaining": 0, "slides": [] as [Any], "message": "Every slide of the folder is saved already."])
        }
        let shared = try list.shared.map { try slideFiles(in: $0, of: folder) } ?? []
        guard !shared.contains(where: { $0.path == LocalSite.entryFile }) else {
            throw MCPError.invalidInput("Nothing was saved. The shared folder cannot hold an \(LocalSite.entryFile): each slide has its own page.")
        }
        let places = try await Self.slideIDs(atPlaces: batch.compactMap { Self.trimmedOrNil($0.slide) })
        var drafts: [SlideDraft] = []
        var kept: [String] = []
        for entry in batch {
            do {
                let slide = Self.trimmedOrNil(entry.slide).map { places[$0] ?? $0 }
                var notes = entry.notes
                if let id = slide.flatMap(Self.siteHandle), notes != nil, entry.keep_notes == true, await Self.notes(ofSlide: id) != nil {
                    notes = nil
                    kept.append(entry.key)
                }
                guard let content = entry.folder else {
                    guard let slide, let given = entry.notes, entry.title == nil, entry.sources == nil, entry.under == nil else {
                        throw MCPError.invalidInput("an entry without a folder writes notes only: it has slide and notes, and no title, sources or under.")
                    }
                    guard given.count <= SlideNotes.mostLetters else {
                        throw MCPError.invalidInput("notes can be at most \(SlideNotes.mostLetters) letters; these are \(given.count).")
                    }
                    let id = Self.siteHandle(slide)?.lowercased()
                    guard let existing = library.first(where: { $0.id.lowercased() == id }) else { throw MCPError.notFound("No slide of yours is \(slide).") }
                    drafts.append(SlideDraft(existing: existing, title: existing.title, files: [], key: entry.key, notes: notes, changesSlide: false))
                    continue
                }
                var fields: [String: Any] = [:]
                if let title = entry.title { fields["title"] = title }
                if let slide { fields["slide"] = slide }
                // A changed slide keeps the sources it has unless the list names others.
                if let sources = entry.sources { fields["sources"] = sources } else if entry.slide == nil { fields["sources"] = [String]() }
                if let notes { fields["notes"] = notes }
                var draft = try await slideDraft(fields, shared: shared, files: try slideFiles(in: content, of: folder))
                draft.key = entry.key
                draft.under = onCanvas || deck != nil ? entry.under.map { ids[$0].map(KnowledgeMap.slideRef) ?? $0 } : nil
                drafts.append(draft)
            } catch {
                throw MCPError.invalidInput("Nothing was saved. \(entry.key): \(error.localizedDescription)")
            }
        }
        let keys = Set(batch.map(\.key))
        let outside = Array(Set(drafts.compactMap(\.under).filter { !keys.contains($0) }))
        if let deck {
            try await Self.checkDeck(deck, takes: drafts.filter { $0.existing == nil }.count, under: outside)
        } else if onCanvas {
            try await Self.checkSlideCanvas(under: outside)
        }

        var refs: [String: String] = [:]
        var steps: [(ref: String, under: String?)] = []
        var findings: [SlideCheck.Finding] = []
        var saved = 0
        var failure: String?
        for draft in drafts {
            guard let key = draft.key else { continue }
            do {
                let slide = try await saveSlide(draft)
                ids[key] = slide.record.id
                try JSONEncoder().encode(ids).write(to: savedFile, options: .atomic)
                refs[key] = KnowledgeMap.slideRef(slide.record.id)
                saved += 1
                // A changed slide stays where it is on its canvases.
                if draft.existing == nil || draft.under != nil {
                    steps.append((KnowledgeMap.slideRef(slide.record.id), draft.under.map { refs[$0] ?? $0 }))
                }
                findings += SlideCheck.findings(in: slide.files).map { SlideCheck.Finding(path: "‘\(draft.title)’ \($0.path)", signs: $0.signs) }
            } catch {
                // What is saved still goes on the canvas; the rest waits for the next call.
                failure = "\(key) stopped it: \(error.localizedDescription)"
                break
            }
        }

        var answer: [String: Any] = [
            "saved": saved, "remaining": waiting.count - saved,
            "slides": batch.prefix(saved).map { ["key": $0.key, "slide_id": ids[$0.key] ?? ""] },
        ]
        var message = "Saved \(saved) of the folder's slides; \(waiting.count - saved) remain."
        if !kept.isEmpty {
            answer["kept_notes"] = kept
            message += " \(kept.count) had notes already and kept them."
        }
        if let failure { message += " " + failure }
        if let deck, !steps.isEmpty {
            do {
                answer["deck"] = try await Self.putInDeck(deck, steps.map { (slideID: Self.siteHandle($0.ref) ?? $0.ref, under: $0.under) })
            } catch {
                message += " They are in the library, but not in the deck: \(error.localizedDescription) Put them there with save_slide_deck; the folder's next call does not."
            }
        } else if onCanvas, !steps.isEmpty {
            do {
                answer["canvas"] = try await Self.placeSlides(steps)
            } catch {
                message += " They are in the library, but not on the canvas: \(error.localizedDescription) Put them there with place_on_canvas or canvas_region; the folder's next call does not."
            }
        }
        if !findings.isEmpty {
            answer["slide_check"] = findings.prefix(12).map { ["path": $0.path, "found": $0.signs.joined(separator: ", ")] }
            message += " " + SlideCheck.sentence(findings)
        }
        answer["message"] = message
        return try jsonString(answer)
    }

    /// The files of a folder inside the folder of slides. Whatever would be
    /// left out refuses it: a slide without one of its files is not that slide.
    private func slideFiles(in name: String, of folder: URL) throws -> [SiteFile] {
        guard let root = Self.realFilePath(folder.path), let path = Self.realFilePath(folder.appendingPathComponent(name).path),
              path.hasPrefix(root + "/") else {
            throw MCPError.invalidInput("\(name) is not a folder inside \(folder.path).")
        }
        let read = try Self.filesInFolder(at: URL(fileURLWithPath: path))
        guard read.skipped.isEmpty else { throw MCPError.invalidInput("\(name) holds what cannot be saved: \(read.skipped.joined(separator: "; ")).") }
        return read.files
    }

    private func slideDraft(_ fields: [String: Any], shared: [SiteFile], files read: [SiteFile]? = nil) async throws -> SlideDraft {
        var existing: Slide?
        if let handle = Self.trimmedOrNil(fields["slide"] as? String) { existing = try await librarySlide(handle) }
        let given = Self.trimmedOrNil((fields["title"] as? String)?.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression))
        guard let title = given ?? existing?.title else { throw MCPError.invalidInput("title is required for a new slide.") }

        let html = (fields["html"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        var files: [SiteFile]
        if let read { files = read } else { files = try await slideFiles(html: html, files: fields["files"] as? [Any]) }
        let own = Set(files.map { $0.path.lowercased() })
        files += shared.filter { !own.contains($0.path.lowercased()) }
        // A folder holds the whole slide; a call names only the files that change.
        if let existing, read == nil {
            let stored = try await notebookFileStorage.localSiteFiles(artifactID: existing.id) ?? []
            _ = try Self.mergeStoredSiteFiles(into: &files, stored: stored, removeFiles: fields["remove_files"] as? [String] ?? [])
        }
        files.removeAll { SiteSourceCards.isGenerated($0.path) }
        guard let page = files.firstIndex(where: { $0.path == LocalSite.entryFile }),
              let text = String(data: files[page].data, encoding: .utf8) else {
            throw MCPError.invalidInput("html is required for a new slide.")
        }
        files[page] = SiteFile(path: LocalSite.entryFile, data: Data(SlidePage.page(from: text, title: title).utf8))
        try Self.checkSlide(files)

        var sources: [String]?
        if let named = fields["sources"] as? [String] {
            let found = try resolveAnimationSources(named)
            guard found.unresolved.isEmpty else {
                throw MCPError.invalidInput("no library source answers to \(found.unresolved.joined(separator: ", ")).")
            }
            sources = found.resolved
        }
        let notes = fields["notes"] as? String
        if let notes, notes.count > SlideNotes.mostLetters {
            throw MCPError.invalidInput("notes can be at most \(SlideNotes.mostLetters) letters; these are \(notes.count).")
        }
        let ownFields = ["title", "html", "files", "remove_files", "sources"]
        return SlideDraft(
            existing: existing, title: title, files: files, sources: sources,
            key: Self.trimmedOrNil(fields["key"] as? String), under: Self.trimmedOrNil(fields["under"] as? String),
            talk: try await Self.talkAddress(fields["talk"] as? String), notes: notes,
            changesSlide: existing == nil || read != nil || !shared.isEmpty || ownFields.contains { fields[$0] != nil }
        )
    }

    /// The files a call passes, with each picture it names by its address in
    /// ForeverLM (`image`) drawn from the library.
    private func slideFiles(html: String?, files raw: [Any]?) async throws -> [SiteFile] {
        var written: [Any] = []
        var pictures: [SiteFile] = []
        for entry in raw ?? [] {
            guard let fields = entry as? [String: Any], let address = Self.trimmedOrNil(fields["image"] as? String) else {
                written.append(entry)
                continue
            }
            guard fields["content"] == nil, fields["content_base64"] == nil else {
                throw MCPError.invalidInput("pass exactly one of content, content_base64 and image for a file.")
            }
            guard let path = (fields["path"] as? String).flatMap(LocalSite.normalizePath), path != LocalSite.entryFile else {
                throw MCPError.invalidInput("a file with image needs a path beside the slide's page, such as figure.jpg.")
            }
            let line = address.contains("](") ? address : "![](\(address))"
            let drawn = await notebookFileStorage.renderDocPictures(in: line, forSlide: true)
            guard let picture = drawn.pictures.values.first else {
                throw MCPError.invalidInput("\(path): \(drawn.failures.first?.reason ?? "image is not a foreverlm://image address").")
            }
            pictures.append(SiteFile(path: path, data: picture.data))
        }
        let files = try Self.inlineSiteFiles(html: html, files: written, requireEntry: false)
        let paths = (files + pictures).map { $0.path.lowercased() }
        guard Set(paths).count == paths.count else { throw MCPError.invalidInput("two files have the same path.") }
        return files + pictures
    }

    /// The files are one slide's: a page that marks one, within a record's size.
    static func checkSlide(_ files: [SiteFile]) throws {
        let page = files.first { $0.path == LocalSite.entryFile }.flatMap { String(data: $0.data, encoding: .utf8) } ?? ""
        do { _ = try SlidePage.slide(inHTML: page) } catch { throw MCPError.invalidInput(error.localizedDescription) }
        try checkLocalSiteSize(files, noun: "slide")
    }

    private func saveSlide(_ draft: SlideDraft) async throws -> (record: ArtifactRecord, files: [SiteFile], unresolved: [String]) {
        if let existing = draft.existing, !draft.changesSlide {
            try await Self.setTalk(draft.talk, of: existing.id)
            try await Self.setNotes(draft.notes, of: existing.id)
            return (existing.record, draft.files, [])
        }
        var files = draft.files
        let cards = await SiteSourceCards.attach(
            to: &files,
            lookup: { token in await self.siteSourceCard(forToken: token) },
            lookupAddresses: { addresses in await self.siteSourceCards(forWebAddresses: addresses, teamID: nil) }
        )
        try Self.checkLocalSiteSize(files, noun: "slide")
        let page = files.first { $0.path == LocalSite.entryFile }.flatMap { String(data: $0.data, encoding: .utf8) } ?? ""
        // The card script draws foreverlm:// links and addresses; the web form
        // of a source link stays the link it is, and still names a source.
        var linked = cards.cards.values.map(\.sourceID)
        var unresolved = cards.unresolved
        let store = try? knowledgeStore()
        for token in SiteSourceCards.webFormTokens(inHTML: page) {
            if let id = try? store?.resolveSourceID(forLinkToken: token) {
                linked.append(id)
            } else if !unresolved.contains(token) {
                unresolved.append(token)
            }
        }
        let sourceIDs = Array(Set((draft.sources ?? draft.existing?.sourceIDs ?? []) + linked)).sorted()
        do {
            var record = try await notebookFileStorage.saveLocalSite(
                artifactID: draft.existing?.id, title: draft.title, files: files,
                textCopy: LocalSite.visibleText(ofHTML: page), kind: .slide, sourceIDs: sourceIDs
            )
            if draft.existing != nil {
                record = try await notebookFileStorage.setArtifactGrounding(artifactID: record.id, sourceIDs: sourceIDs)
            }
            try await Self.setTalk(draft.talk, of: record.id)
            try await Self.setNotes(draft.notes, of: record.id)
            return (record, files, unresolved)
        } catch let error as ArtifactError {
            throw MCPError.invalidInput(error.localizedDescription)
        }
    }

    private static func slideRow(id: String, title: String, sourceIDs: [String]) -> [String: Any] {
        ["slide_id": id, "item_id": KnowledgeMap.slideRef(id), "title": title, "source_ids": sourceIDs]
    }

    // MARK: On the open canvas

    /// The open canvas, ready for an edit of its slides.
    @MainActor
    private static func slideCanvas() async throws -> (StudioViewModel, KnowledgeMapModel) {
        let (studio, map) = try await preparedMap(opening: true)
        guard !map.isReadOnly else { throw MCPError.invalidInput("The open canvas is shared with the learner to look at only.") }
        guard map.lens == nil else { throw MCPError.invalidInput("A lens shows on the open canvas: keep it (keep_map_lens) or clear it (clear_map_lens) first.") }
        return (studio, map)
    }

    /// Makes slides just saved known to every window and agent on the canvas
    /// before its row names them, so none draws a card it has no slide for.
    @MainActor
    private static func showNewSlides(on map: KnowledgeMapModel, in studio: StudioViewModel) async throws {
        try await studio.reloadSlides()
        await studio.refreshKnowledgeMapContent(for: map)
        for other in studio.knowledgeMaps(showing: map.mapID) where other !== map {
            await studio.refreshKnowledgeMapContent(for: other)
        }
    }

    @MainActor
    private static func checkSlideCanvas(under: [String]) async throws {
        let (studio, map) = try await slideCanvas()
        await refreshUnknownKinds(under, in: studio)
        for name in under {
            let ref = try cardRef(name, named: "under", in: map)
            guard map.isSlideCard(ref), map.layout.placements[ref] != nil else {
                throw MCPError.invalidInput("Nothing was saved. under names a slide on the open canvas or the key of an earlier slide in this call; \(name) is neither.")
            }
        }
    }

    /// Sets slides down on the open canvas, each under the one it names, as
    /// one step of Undo.
    @MainActor
    private static func placeSlides(_ steps: [(ref: String, under: String?)]) async throws -> [String: Any] {
        let (studio, map) = try await slideCanvas()
        try await showNewSlides(on: map, in: studio)
        let joins = map.isEditGroupOpen
        if !joins { map.beginEditGroup() }
        defer { if !joins { map.endEditGroup() } }
        let tops = steps.filter { $0.under == nil && map.layout.placements[$0.ref] == nil }.map(\.ref)
        if !tops.isEmpty {
            _ = try placeOnCanvas(["item_ids": tops, "w": KnowledgeMap.cardWidthRange.upperBound], map: map)
        }
        // A slide is there before the ones under it are.
        var parents: [String] = []
        var below: [String: [String]] = [:]
        for step in steps {
            guard let under = step.under else { continue }
            if below[under] == nil { parents.append(under) }
            below[under, default: []].append(step.ref)
        }
        _ = try putCanvasSlides(parents.map { (under: $0, names: below[$0] ?? []) }, map: map)
        var answer: [String: Any] = canvasNamed(map.mapID, studio.openCanvasName)
        answer["placed"] = steps.count
        if let first = steps.first { answer["give_the_learner"] = learnerLink(CanvasCardLink.address(canvasID: map.mapID, card: first.ref)) }
        return answer
    }

    // MARK: list_slides, get_slide, delete_slide

    func listSlides(query: String?, sourceID: String?, limit: Int?, offset: Int?) async throws -> String {
        let words = KnowledgeMapSlideSearch.folded(query ?? "").split(whereSeparator: \.isWhitespace)
        let source = Self.trimmedOrNil(sourceID)
        let found = try await notebookFileStorage.loadSlides().filter { slide in
            let title = KnowledgeMapSlideSearch.folded(slide.title)
            return words.allSatisfy { title.contains($0) } && (source == nil || slide.sourceIDs.contains(source!))
        }
        let start = min(max(offset ?? 0, 0), found.count)
        let shown = found[start...].prefix(min(max(limit ?? 100, 1), 500))
        return try jsonString([
            "total": found.count,
            "slides": shown.map { slide -> [String: Any] in
                var row = Self.slideRow(id: slide.id, title: slide.title, sourceIDs: slide.sourceIDs)
                row["updated_at"] = KnowledgeStore.iso8601Formatter.string(from: slide.updatedAt)
                return row
            },
        ])
    }

    func getSlide(_ raw: String?, path: String?) async throws -> String {
        let slide = try await librarySlide(raw)
        if Self.trimmedOrNil(path) != nil { return try await readSiteFile(site: slide.id, path: path) }
        let html = try await notebookFileStorage.readLocalSiteFile(artifactID: slide.id, path: LocalSite.entryFile)
            .flatMap { String(data: $0, encoding: .utf8) }
        let paths = (try await notebookFileStorage.localSiteFilePaths(artifactID: slide.id) ?? []).filter { !SiteSourceCards.isGenerated($0) }
        var row = Self.slideRow(id: slide.id, title: slide.title, sourceIDs: slide.sourceIDs)
        row["updated_at"] = KnowledgeStore.iso8601Formatter.string(from: slide.updatedAt)
        row["open_url"] = ConceptCardLink.address(slide.id)
        row["html"] = html
        if let talk = await Self.talk(ofSlide: slide.id) { row["talk"] = talk }
        if let notes = await Self.notes(ofSlide: slide.id) { row["notes"] = notes }
        row["slide_rule"] = Prompts.oneSlideRule
        row["file_paths"] = paths
        if html == nil { row["note"] = "The slide's page has not reached this Mac from iCloud yet." }
        row["canvases"] = await Self.canvases(holding: slide.id)
        row["decks"] = await Self.decks(holding: slide.id)
        return try jsonString(row)
    }

    @MainActor
    private static func canvases(holding slideID: String) -> [[String: Any]] {
        let ref = KnowledgeMap.slideRef(slideID)
        return (AppModelBridge.studio?.canvasesHolding(ref: ref) ?? []).map {
            ["canvas_id": $0.id, "name": $0.name, "link": CanvasCardLink.address(canvasID: $0.id, card: ref)]
        }
    }

    func deleteSlide(_ raw: String?) async throws -> String {
        let slide = try await librarySlide(raw)
        let canvases = await Self.canvases(holding: slide.id)
        try await notebookFileStorage.deleteArtifact(slide.id)
        if await Self.talk(ofSlide: slide.id) != nil { try await Self.setTalk("", of: slide.id) }
        if await Self.notes(ofSlide: slide.id) != nil { try await Self.setNotes("", of: slide.id) }
        return try jsonString([
            "status": "deleted", "slide_id": slide.id, "was_on": canvases,
            "message": "‘\(slide.title)’ was deleted with its files.",
        ])
    }

    // MARK: move_site_slides

    /// A slide of a site on the open canvas.
    private struct SiteSlide {
        let ref: String
        let artifactID: String
        let page: String
        let figureID: String
        let title: String
    }

    static let movedSlidesVersionName = "Before slides left their sites"

    func moveSiteSlides(itemIDs: [String], apply: Bool, limit rawLimit: Int?) async throws -> [String: Any] {
        let limit = min(max(rawLimit ?? 40, 1), 100)
        let placed = try await Self.siteSlidesOnCanvas(itemIDs)
        let artifacts = Dictionary(
            try await notebookFileStorage.loadArtifacts(notebookID: nil).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }
        )
        var sites: [String: SlidePage.Site] = [:]
        var refused: [[String: Any]] = []
        var linking: [[String: Any]] = []
        var perSite: [String: (slides: Int, bytes: Int, guessed: Set<String>)] = [:]
        var ready: [(slide: SiteSlide, taken: SlidePage.Taken)] = []
        for slide in placed {
            do {
                guard let artifact = artifacts[slide.artifactID] else { throw MCPError.notFound("its site is not in the library.") }
                if sites[artifact.id] == nil {
                    guard let files = try await notebookFileStorage.localSiteFiles(artifactID: artifact.id) else {
                        throw MCPError.notFound("its site's files are not on this Mac.")
                    }
                    // A card of a story is part of its story, on a canvas too.
                    guard !files.contains(where: { $0.path == ConceptStory.fileName }) else { throw MCPError.invalidInput("it is a card of a story, which stays one item.") }
                    sites[artifact.id] = SlidePage.Site(files: files.filter { !SiteSourceCards.isGenerated($0.path) })
                }
                let taken = try sites[artifact.id]!.slide(slide.figureID, on: slide.page)
                try Self.checkSlide(taken.files)
                if !taken.linkedPages.isEmpty { linking.append(["item_id": slide.ref, "title": slide.title, "pages": taken.linkedPages]) }
                var sum = perSite[artifact.id] ?? (0, 0, [])
                sum = (sum.slides + 1, sum.bytes + taken.bytes, sum.guessed.union(taken.guessed))
                perSite[artifact.id] = sum
                // Only what this call moves is held; the rest is only counted.
                if apply, ready.count < limit { ready.append((slide, taken)) }
            } catch {
                refused.append(["item_id": slide.ref, "title": slide.title, "reason": error.localizedDescription])
            }
        }
        let count = perSite.values.reduce(0) { $0 + $1.slides }
        var report: [String: Any] = [
            "slides": count,
            "bytes": perSite.values.reduce(0) { $0 + $1.bytes },
            "sites": perSite.keys.sorted().map { id -> [String: Any] in
                [
                    "site_id": id, "title": artifacts[id]?.title ?? "", "slides": perSite[id]!.slides, "bytes": perSite[id]!.bytes,
                    "files_kept_by_guess": perSite[id]!.guessed.sorted(),
                ]
            },
            "link_to_other_pages": linking,
            "cannot_move": refused,
        ]
        guard apply else {
            report["message"] = "Nothing was changed. Pass apply true to make each a slide of its own."
            return report
        }
        guard !ready.isEmpty else {
            return ["moved": [] as [Any], "remaining": 0, "cannot_move": refused, "message": "No slide of a site is left to move on this canvas."]
        }

        // The slides are made first; the canvas changes only once all are there.
        var made: [String: String] = [:]
        do {
            for (slide, taken) in ready {
                let saved = try await saveSlide(SlideDraft(title: slide.title, files: taken.files))
                made[slide.ref] = saved.record.id
                let state = SiteRecallState(storedValue: Preferences.value(Prefs.Families.siteRecall.key(slide.artifactID)))
                if let kept = SlidePage.schedule(of: taken.slide, from: state) {
                    Preferences.set(kept.storedValue, for: Prefs.Families.siteRecall.key(saved.record.id))
                }
            }
            await PreferenceStore.flushPendingWrites()
            let renamed = Set(try await Self.renameSlides(made.mapValues(KnowledgeMap.slideRef)))
            // One taken off the canvas meanwhile is not kept twice.
            for (ref, id) in made where !renamed.contains(ref) {
                try await notebookFileStorage.deleteArtifact(id)
                made[ref] = nil
            }
        } catch {
            for id in made.values { try? await notebookFileStorage.deleteArtifact(id) }
            throw MCPError.invalidInput("Nothing was moved: \(error.localizedDescription)")
        }
        return [
            "moved": ready.compactMap { entry in made[entry.slide.ref].map { ["from": entry.slide.ref, "slide_id": $0, "title": entry.slide.title] } },
            "remaining": count - made.count,
            "cannot_move": refused,
            "message": "Moved \(made.count). Each is where it was. undo_canvas shows the sites' slides again, and the version ‘\(Self.movedSlidesVersionName)’ has the canvas as it was; the sites are unchanged.",
        ]
    }

    @MainActor
    private static func siteSlidesOnCanvas(_ itemIDs: [String]) async throws -> [SiteSlide] {
        let (studio, map) = try await slideCanvas()
        await refreshUnknownKinds(itemIDs, in: studio)
        let wanted = Set(itemIDs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        return map.layout.placements.keys.sorted().compactMap { ref in
            guard wanted.isEmpty || wanted.contains(ref), let figure = map.figureCards[ref],
                  figure.own != true, map.isSlideCard(ref) else { return nil }
            return SiteSlide(ref: ref, artifactID: figure.artifactID, page: figure.page, figureID: figure.figureID, title: figure.question)
        }
    }

    /// Gives the canvas's cards the slides' refs, the canvas kept as a version
    /// first. Returns the old refs that were changed.
    @MainActor
    private static func renameSlides(_ refs: [String: String]) async throws -> [String] {
        let (studio, map) = try await slideCanvas()
        let versions = try await studio.canvasVersions(of: map.mapID)
        if !versions.contains(where: { $0.name == movedSlidesVersionName && $0.at > Date(timeIntervalSinceNow: -86_400) }) {
            _ = try await studio.saveCanvasVersion(canvasID: map.mapID, name: movedSlidesVersionName)
        }
        // The canvas knows the slides before its cards name them: a write tidies what is under a slide.
        try await showNewSlides(on: map, in: studio)
        guard studio.knowledgeMap === map, refs.values.allSatisfy(map.isSlideCard) else {
            throw MCPError.invalidInput("Another canvas was opened, or the slides could not be read yet. Try again.")
        }
        var renamed: [String] = []
        map.updateLayout(sealed: true) { row, at in renamed = row.rename(refs, at: at) }
        await studio.refreshKnowledgeMapContent()
        return renamed
    }
}
#endif
