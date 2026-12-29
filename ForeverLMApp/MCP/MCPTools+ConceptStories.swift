import Foundation

/// A story made of cards inside one concept card (`ConceptStory`): read it, and change its cards,
/// rows and own fields without writing the file again. Saves go through the path `save_site` takes,
/// so what a change replaces is kept as a version (`restore_site_version`).
extension MCPDataStore {
    // MARK: get_card_story

    func getCardStory(animation handle: String, card: String?, depth: Int?) async throws -> String {
        let artifact = try await storyCard(handle)
        let story = try await storyFile(of: artifact)
        let map = ConceptStoryMap(try ConceptStory.decoded(ConceptStoryEdit.data(story)))
        var payload: [String: Any] = [
            "animation_id": artifact.id,
            "title": map.story.title,
            "card_count": map.order.count,
            "url": ConceptCardLink.address(artifact.id),
            "slide_rule": Prompts.oneSlideRule,
        ]
        // A slide of the story as the Canvas names it is that card.
        let slide = KnowledgeMap.ItemRef(handle.trimmingCharacters(in: .whitespacesAndNewlines))?.figureParts?.figureID
        guard let name = Self.trimmedOrNil(card) ?? slide.flatMap({ map.card(named: $0) }) else {
            payload["story"] = story.filter { ConceptStoryEdit.storyFields.contains($0.key) && $0.key != "codes" }
            payload["outline"] = Self.storyOutline(map, under: nil, depth: depth)
            return try jsonString(payload)
        }
        guard let id = map.card(named: name), let place = map[id] else {
            throw MCPError.invalidInput("No card of ‘\(artifact.title)’ answers to \(name). Call get_card_story without card for the outline, which names every card's id.")
        }
        var fields = try ConceptStoryEdit.object(from: JSONEncoder().encode(place.card))
        fields["rows"] = nil
        payload["card"] = fields
        payload["code"] = place.code
        payload["link"] = ConceptCardLink.address(artifact.id, part: id)
        payload["row"] = place.row
        if let parent = place.parent { payload["under_card"] = parent }
        payload["rows_under_it"] = Self.storyOutline(map, under: id, depth: depth)
        return try jsonString(payload)
    }

    /// The story from the top, or from under one card, a line a card: its code, id and title,
    /// indented by its depth, under its row's name and its section.
    static func storyOutline(_ map: ConceptStoryMap, under id: String?, depth: Int?) -> String {
        var lines: [String] = []
        func write(_ cards: [ConceptStory.Card], _ level: Int) {
            var heading: String?
            for card in cards {
                let indent = String(repeating: "  ", count: level)
                if let next = card.heading, next != heading { lines.append("\(indent)# \(next)") }
                heading = card.heading
                lines.append("\(indent)\(map[card.id]?.code ?? "") \(card.id): \(card.title)")
                if let depth, level >= depth {
                    let below = card.rows?.reduce(0) { $0 + $1.cards.count } ?? 0
                    if below > 0 { lines.append("\(indent)  … \(below) cards under it") }
                    continue
                }
                for row in card.rows ?? [] {
                    lines.append("\(indent)  [row \(row.id)] \(row.name ?? "")")
                    write(row.cards, level + 1)
                }
            }
        }
        if let id {
            for row in map[id]?.card.rows ?? [] {
                lines.append("[row \(row.id)] \(row.name ?? "")")
                write(row.cards, 0)
            }
        } else {
            write(map.story.cards, 0)
        }
        return lines.joined(separator: "\n")
    }

    // MARK: edit_card_story

    func editCardStory(animation handle: String, changes: [Any], note: String?, preview: Bool) async throws -> String {
        let artifact = try await storyCard(handle)
        guard !changes.isEmpty else { throw MCPError.invalidInput("changes is empty: name at least one.") }
        let edited: (story: ConceptStoryEdit.Object, done: [String])
        do {
            edited = try ConceptStoryEdit.apply(changes, to: try await storyFile(of: artifact))
        } catch let failure as ConceptStoryEdit.Failure {
            throw MCPError.invalidInput("Nothing was changed. \(failure.message)")
        }
        let data = try ConceptStoryEdit.data(edited.story)
        var files = try await notebookFileStorage.localSiteFiles(artifactID: artifact.id) ?? []
        files.removeAll { $0.path == ConceptStory.fileName }
        files.append(SiteFile(path: ConceptStory.fileName, data: data))
        let before = files.first { $0.path == LocalSite.entryFile }?.data
        guard let story = try Self.settleStory(in: &files) else { throw MCPError.invalidInput("Nothing was changed: the story could not be read back.") }
        let map = ConceptStoryMap(story)
        var payload: [String: Any] = [
            "status": preview ? "preview" : "changed",
            "animation_id": artifact.id,
            "changes": edited.done,
            "card_count": map.order.count,
        ]
        guard !preview else {
            payload["outline"] = Self.storyOutline(map, under: nil, depth: 1)
            payload["message"] = "Nothing was changed. Call it again without preview to make these changes."
            return try jsonString(payload)
        }
        var changed: [[String: Any]] = [["path": ConceptStory.fileName, "content": String(decoding: data, as: UTF8.self)]]
        if let page = files.first(where: { $0.path == LocalSite.entryFile })?.data, page != before {
            changed.append(["path": LocalSite.entryFile, "content": String(decoding: page, as: UTF8.self)])
        }
        let known = Set(try await notebookFileStorage.siteVersions(artifactID: artifact.id).map(\.id))
        let saved = try await saveSiteFiles(
            site: artifact.id, title: nil, html: nil, files: changed,
            repository: nil, repositoryPath: nil, ref: nil,
            removeFiles: [], replaceAll: false,
            homeNotebookID: nil, notebookIDs: [],
            readRepository: nil,
            allowAnimation: true
        )
        if Self.trimmedOrNil(note) != nil { await recordExplainerChange(note, on: saved.artifact) }
        let kept = try await notebookFileStorage.siteVersions(artifactID: artifact.id).first { !known.contains($0.id) }
        payload["replaced_version_id"] = kept.map { $0.id as Any } ?? NSNull()
        payload["message"] = "Changed the story of ‘\(saved.artifact.title)’. Where the learner has it open, it has redrawn in place."
            + (kept == nil ? "" : " restore_site_version with site \"\(artifact.id)\" undoes this.")
            + SlideCheck.sentence(for: saved)
        payload.merge(SlideCheck.fields(for: saved)) { _, new in new }
        return try jsonString(payload)
    }

    // MARK: -

    func storyCard(_ handle: String) async throws -> ArtifactRecord {
        let artifact = try await librarySite(handle)
        guard artifact.kind != .slide else {
            throw MCPError.invalidInput("‘\(artifact.title)’ is a slide of its own, not a story made of cards. Read it with get_slide and change it with edit_slide.")
        }
        guard artifact.isAnimation else {
            let slide = KnowledgeMap.ItemRef(handle.trimmingCharacters(in: .whitespacesAndNewlines))?.figureParts
            let file = slide.map { "path \"\($0.page)\", where this slide is the element with id \"\($0.figureID)\"" } ?? "the path of the page"
            throw MCPError.invalidInput("‘\(artifact.title)’ is a Site, not a story made of cards. Read it with read_site_file (site \"\(artifact.id)\", \(file)) and change it with edit_site_file.")
        }
        return artifact
    }

    func storyFile(of artifact: ArtifactRecord) async throws -> ConceptStoryEdit.Object {
        guard let data = try await notebookFileStorage.readLocalSiteFile(artifactID: artifact.id, path: ConceptStory.fileName) else {
            throw MCPError.invalidInput("‘\(artifact.title)’ is one page, not a story made of cards: it has no \(ConceptStory.fileName). Change it with edit_site_file, or save a story with save_animation.")
        }
        return try ConceptStoryEdit.object(from: data)
    }

    /// Checks the story among a card's files, and writes its page where the card has none of its
    /// own. Nil for a card that is no story; a story with a fault is refused with every fault named.
    static func settleStory(in files: inout [SiteFile]) throws -> ConceptStory? {
        guard let file = files.first(where: { $0.path == ConceptStory.fileName }) else { return nil }
        let story: ConceptStory
        do {
            story = try ConceptStory.decoded(file.data)
        } catch {
            throw MCPError.invalidInput("\(ConceptStory.fileName) is not a story: \(String(describing: error).prefix(400))")
        }
        let paths = Set(files.map(\.path))
        let scripts = Dictionary(files.filter { story.drawings?.contains($0.path) == true }
            .map { ($0.path, String(decoding: $0.data, as: UTF8.self)) }, uniquingKeysWith: { first, _ in first })
        let problems = story.problems(files: paths, scripts: scripts)
        guard problems.isEmpty else {
            let shown = problems.prefix(12).joined(separator: "; ")
            throw MCPError.invalidInput("Nothing was saved. \(ConceptStory.fileName) has \(problems.count) fault\(problems.count == 1 ? "" : "s"): \(shown)\(problems.count > 12 ? "; and \(problems.count - 12) more" : "").")
        }
        let page = files.first { $0.path == LocalSite.entryFile }
        if page == nil || String(decoding: page?.data ?? Data(), as: UTF8.self).contains(ConceptStoryStage.pageMarker) {
            files.removeAll { $0.path == LocalSite.entryFile }
            files.insert(SiteFile(path: LocalSite.entryFile, data: Data(ConceptStoryStage.page(story).utf8)), at: 0)
        }
        return story
    }
}
