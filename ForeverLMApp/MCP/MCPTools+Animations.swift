import Foundation
import os

// MARK: - Animations: moving explanations of a source, kept like a site

/// `save_animation`, `list_animations` and `delete_animation`: an animation is
/// how something in a source works, drawn as code — HTML, SVG and script that
/// plays and can be scrubbed or toggled, or a video file a tool such as Manim
/// rendered — by the chat here or by Claude or Codex through the plugin, and
/// kept in the library linked to the sources it explains.
///
/// The product owner (2026-09-17), on a paper about empagliflozin and cardiac
/// energetics: "I would like to see an animation of how it's working and
/// affecting the Krebs cycle, ETC; and which of those steps are in the
/// mitochondria versus not … if I could actually see the flow of electrons
/// and the intermediates being generated, either with EMPA or without it."
/// And: "I also need to be able to do this in Codex or Claude and then use
/// MCP to save the actual animation in ForeverLM."
///
/// The files are kept exactly as a Site's are — in the library, under the
/// record's folder, synced through the learner's iCloud with the record, and
/// served in the app from `foreverlm-site://<id>/` under the same sandbox and
/// source cards — and the record is the same page a Site gets, with two
/// things of its own: `kind = animation`, which puts it under Animations
/// rather than Sites, and `sourceIDs`, the sources it is about. Like a Site,
/// it is never put on the web. Spec: docs/animations-design.md.
extension MCPDataStore {

    /// Video files a rendered animation arrives as. One of these alone, with
    /// no entry page, gets a player page written for it.
    static let animationVideoExtensions: Set<String> = ["mp4", "webm", "mov", "m4v"]

    /// The path a lone video is served under when the caller passed no page.
    static let animationPlayerPage = LocalSite.entryFile

    /// What resolving a `sources` argument found.
    struct AnimationSources: Equatable {
        /// Library source ids, in the order first named, each once.
        var resolved: [String] = []
        /// Tokens no source answered to, as passed.
        var unresolved: [String] = []
    }

    // MARK: save_animation

    func saveAnimation(
        animation: String?,
        title: String?,
        description rawDescription: String?,
        html: String?,
        files rawFiles: [Any]?,
        sources rawSources: [String],
        removeFiles: [String] = [],
        replaceAll: Bool = false,
        homeNotebookID: String?,
        notebookIDs: [String],
        changeNote: String? = nil,
        quizIntro: String? = nil,
        pictureParts rawPictureParts: [Any]? = nil,
        links rawLinks: [Any]? = nil,
        branch: ConceptCardManifest.Branch? = nil,
        importsLinkedPapers: Bool = false,
        readLocalFile: @Sendable (String) throws -> Data = { try Data(contentsOf: URL(fileURLWithPath: $0), options: [.mappedIfSafe]) }
    ) async throws -> String {
        // The animation being updated, when the handle names one. A handle
        // that names a Site is refused rather than quietly re-kinded: the
        // Site's own tool changes it. A handle that names nothing here is
        // refused too — an update is of something this library has.
        var existing: ArtifactRecord? = nil
        if let handle = Self.trimmedOrNil(animation) {
            guard let found = try await existingSiteArtifact(handle: handle) else {
                throw MCPError.invalidInput("No animation of yours is named \(handle). Pass the animation_id from save_animation or list_animations, or omit animation to save a new one.")
            }
            guard found.kind != .slide else {
                throw MCPError.invalidInput("‘\(found.title)’ is a slide, not an animation. Change it with save_slides or edit_slide.")
            }
            guard found.isAnimation else {
                throw MCPError.invalidInput("‘\(found.title)’ is a Site, not an animation. Change it with save_site, or omit animation to save a new animation.")
            }
            existing = found
        }

        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression) ?? ""
        guard !trimmedTitle.isEmpty || existing?.title.isEmpty == false else {
            throw MCPError.invalidInput("title is required for a new animation: what the Animations list and the page call it.")
        }
        let animationTitle = trimmedTitle.isEmpty ? existing!.title : trimmedTitle
        // What the card shows, in words: shown beside its picture
        // (`ConceptCardPoint`). An update that passes none keeps the one the
        // card has, read back out of its text copy before its files change;
        // without that, changing a card's links or quiz dropped its words.
        var description = rawDescription?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if description.isEmpty, let existing {
            description = await notebookFileStorage.conceptDescription(of: existing.id) ?? ""
        }

        // The sources it is about. A new animation that names sources none
        // of which resolve is refused: a typo must never save an unlinked
        // animation as if it were linked. No sources at all is allowed — a
        // concept the learner named — and the result says so.
        let sources = try resolveAnimationSources(rawSources)
        if existing == nil, !rawSources.isEmpty, sources.resolved.isEmpty {
            throw MCPError.invalidInput("No library source answers to \(sources.unresolved.joined(separator: ", ")). Pass the source ids from list_sources or search_sources_semantic, a foreverlm://source/<id> link, or a web address the library holds (a DOI, an arXiv page) — or pass sources: [] for an animation about no source.")
        }

        // The files: inline (content, content_base64) or read from this Mac
        // (local_path) — the route a video rendered here takes, since a
        // 20 MB file has no business travelling as base64 inside a tool call.
        let (inlineEntries, localEntries) = try Self.splitAnimationFiles(rawFiles)
        let merging = existing != nil && !replaceAll
        var siteFiles = try Self.inlineSiteFiles(html: html, files: inlineEntries.isEmpty ? nil : inlineEntries, requireEntry: false)
        for entry in localEntries {
            let file = try Self.localSiteFile(entry, validate: { try self.validateClientProvidedPath($0) }, read: readLocalFile)
            guard !siteFiles.contains(where: { $0.path.lowercased() == file.path.lowercased() }) else {
                throw MCPError.invalidInput("The file \(file.path) appears twice.")
            }
            siteFiles.append(file)
        }
        // A page the caller wrote in this call, rather than one kept from
        // before or written here around a lone picture or video.
        let callerWrotePage = siteFiles.contains { SiteSourceCards.isHTML($0.path) }
        // An update may change only the cards it links to.
        let changesOnlyLinks = existing != nil && rawLinks != nil && !replaceAll
        guard !siteFiles.isEmpty || changesOnlyLinks else {
            throw MCPError.invalidInput("Pass the animation's files: html for a one-page animation, or files — HTML, SVG, CSS and JavaScript with index.html at the root, or one video file (mp4, webm, mov, m4v) with or without a page around it. A file can be passed as content, content_base64, or local_path to a file on this Mac.")
        }

        var kept: [String] = []
        var removed: [String] = []
        if merging, let existing {
            let stored = try await notebookFileStorage.localSiteFiles(artifactID: existing.id) ?? []
            let merge = try Self.mergeStoredSiteFiles(into: &siteFiles, stored: stored, removeFiles: removeFiles)
            kept = merge.kept
            removed = merge.removed
        }

        // The concept cards it works with (`ConceptLink`), kept with its own
        // files as concept.json, so they sync with the card. Links passed
        // replace the card's own; omitted, the stored ones stay.
        var savedLinks: [ConceptLink]? = nil
        if rawLinks != nil || branch != nil {
            let storedManifest = siteFiles.first { $0.path.lowercased() == ConceptCardManifest.fileName }
            var manifest = ConceptCardManifest.decoded(storedManifest?.data) ?? ConceptCardManifest()
            if let rawLinks {
                manifest.links = try await resolveConceptLinks(rawLinks, savingTitle: animationTitle, existingID: existing?.id)
                savedLinks = manifest.links
            }
            if let branch { manifest.branch = branch }
            siteFiles.removeAll { $0.path.lowercased() == ConceptCardManifest.fileName }
            if !manifest.isEmpty {
                siteFiles.append(SiteFile(path: ConceptCardManifest.fileName, data: manifest.encoded()))
            }
        }

        // The quiz: the opening question, and for a lone picture the parts
        // to cover, each with its question (`LocalSiteServing.recallQuizScript`).
        let intro = quizIntro?.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pictureParts = try Self.conceptPictureParts(rawPictureParts)

        // What a story of cards held is slides in a deck now (product owner, 2027-01-01).
        if existing == nil, siteFiles.contains(where: { $0.path.lowercased() == ConceptStory.fileName }) {
            throw MCPError.invalidInput("Nothing was saved. A new set of cards is a deck of slides now, one slide a card: make the deck with save_slide_deck (name), then pass its deck_id as deck to save_slides, each slide with key, title and html, a deeper one with under. story.json only changes a story saved before.")
        }
        // A story saved before is checked whole, and its page written.
        let isStory = try Self.settleStory(in: &siteFiles) != nil

        // A lone video with no page around it gets one: the title, the
        // description and a looping player, from a fixed template.
        var playerPageWritten = false
        if !siteFiles.contains(where: { $0.path == LocalSite.entryFile }) {
            let videos = siteFiles.filter { Self.isAnimationVideoPath($0.path) }
            let pictures = siteFiles.filter { Self.isConceptPicturePath($0.path) }
            if videos.isEmpty, pictures.count == 1 {
                // A concept card that is one picture (product owner,
                // 2026-12-18: "basically images that explain ideas; ... the
                // exact implementation format should be fluid"): a page that
                // shows the picture and nothing but its title.
                let page = Self.conceptPictureHTML(title: animationTitle, picturePath: pictures[0].path, intro: intro, parts: pictureParts)
                siteFiles.insert(SiteFile(path: Self.animationPlayerPage, data: Data(page.utf8)), at: 0)
                playerPageWritten = true
            } else {
                guard videos.count == 1 else {
                    throw MCPError.invalidInput(videos.isEmpty
                        ? "The concept would have no \(LocalSite.entryFile): pass one as html or as a file named index.html, or pass exactly one video file (mp4, webm, mov, m4v) or one picture (png, jpg, gif, webp, svg) and a page is written around it."
                        : "Several video files and no \(LocalSite.entryFile): pass a page that plays them, or one video at a time.")
                }
                let page = Self.animationPlayerHTML(title: animationTitle, description: description, videoPath: videos[0].path)
                siteFiles.insert(SiteFile(path: Self.animationPlayerPage, data: Data(page.utf8)), at: 0)
                playerPageWritten = true
            }
        }
        var writtenAroundPicture = playerPageWritten && siteFiles.contains { Self.isConceptPicturePath($0.path) }
        // New parts for a picture concept saved before: its page is written
        // again around the same picture.
        let storedPictures = siteFiles.filter { Self.isConceptPicturePath($0.path) }
        if !pictureParts.isEmpty, !writtenAroundPicture, storedPictures.count == 1,
           let index = siteFiles.firstIndex(where: { $0.path == LocalSite.entryFile }),
           String(data: siteFiles[index].data, encoding: .utf8)?.contains(Self.conceptPictureMarker) == true {
            let page = Self.conceptPictureHTML(title: animationTitle, picturePath: storedPictures[0].path, intro: intro, parts: pictureParts)
            siteFiles[index] = SiteFile(path: LocalSite.entryFile, data: Data(page.utf8))
            writtenAroundPicture = true
        }
        if !pictureParts.isEmpty, !writtenAroundPicture {
            throw MCPError.invalidInput("picture_parts are for a slide given as one picture file with no index.html. On a page you wrote, mark each part to quiz with an id and data-recall=\"<its question>\" instead.")
        }
        // The opening question on a page the caller wrote goes on its body,
        // unless the page already asks one.
        if !intro.isEmpty, !writtenAroundPicture,
           let index = siteFiles.firstIndex(where: { $0.path == LocalSite.entryFile }),
           let html = String(data: siteFiles[index].data, encoding: .utf8) {
            siteFiles[index] = SiteFile(path: LocalSite.entryFile, data: Data(Self.addingQuizIntro(intro, to: html).utf8))
        }

        // Library sources the pages link draw as the app's banner cards,
        // exactly as on a Site. The sources it is about are named on the
        // record. Where it is filed follows decision 17 of the teams design:
        // the learner's own entry takes the Notebooks of My Library, and a
        // team named through one of its Notebooks gets a copy.
        let filing = try await pageFiling(existing: existing, homeNotebookID: homeNotebookID, notebookIDs: notebookIDs)
        var existingTeamID = existing?.teamID
        if existingTeamID == nil, let existing {
            existingTeamID = try await notebookFileStorage.teamsHoldingArtifact(existing.id).first?.id
        }
        let animationTeamID = existingTeamID ?? filing.teamNotebookIDs.keys.sorted().first
        let sourceCards = await SiteSourceCards.attach(
            to: &siteFiles,
            lookup: { token in await self.siteSourceCard(forToken: token) },
            lookupAddresses: { addresses in
                await self.siteSourceCards(forWebAddresses: addresses, teamID: animationTeamID)
            }
        )
        try Self.checkLocalSiteSize(siteFiles, noun: "animation")

        // What chat, review and search read of it: the description, the
        // page's visible text, and the sources by name. An update that names
        // sources replaces them; one that names none keeps what it had.
        let sourceIDs = existing == nil ? sources.resolved : (sources.resolved.isEmpty ? existing!.sourceIDs : sources.resolved)
        let indexHTML = siteFiles.first(where: { $0.path == LocalSite.entryFile }).flatMap { String(data: $0.data, encoding: .utf8) } ?? ""
        let textCopy = Self.animationTextCopy(
            description: description,
            pageText: LocalSite.visibleText(ofHTML: indexHTML),
            sourceTitles: try animationSourceDescriptors(for: sourceIDs).map { $0["title"] as? String ?? "" }
        )
        var artifact: ArtifactRecord
        do {
            artifact = try await notebookFileStorage.saveLocalSite(
                artifactID: existing?.id,
                title: animationTitle,
                files: siteFiles,
                textCopy: textCopy,
                homeNotebookID: filing.homeNotebookID,
                linkedNotebookIDs: filing.linkedNotebookIDs,
                kind: .animation,
                sourceIDs: sourceIDs
            )
        } catch let error as ArtifactError {
            throw MCPError.invalidInput(error.localizedDescription)
        }
        if existing != nil, !sources.resolved.isEmpty {
            artifact = try await notebookFileStorage.setArtifactGrounding(artifactID: artifact.id, sourceIDs: sources.resolved)
        }
        let teamCopyIDs = try await refreshTeamCopies(ofPage: artifact.id, previouslyIn: existing?.teamID, filing: filing)
        let saved = SiteSave(
            artifact: artifact,
            created: existing == nil,
            files: siteFiles,
            kept: kept,
            removed: removed,
            sourceCards: sourceCards,
            teamCopyIDs: teamCopyIDs
        )

        let sourceDescriptors = try animationSourceDescriptors(for: artifact.sourceIDs)
        var message = saveMessage(saved, noun: "animation", section: "Animations", tool: "save_animation") + " "
        if sourceDescriptors.isEmpty {
            message += "It is about no library source; pass sources to link it to the papers or articles it explains. "
        } else {
            let names = sourceDescriptors.compactMap { $0["title"] as? String }
            message += "It is linked to \(names.count) source\(names.count == 1 ? "" : "s"): \(names.joined(separator: "; ")). "
        }
        if !sources.unresolved.isEmpty {
            message += "No library source answers to \(sources.unresolved.joined(separator: ", ")); check the ids with list_sources. "
        }
        // A paper the card links is a paper the learner will want to open, so
        // one the library lacks is imported (product owner, 2026-12-21: "if
        // certain cards list a paper link; then i think that one should
        // generally have been ingested to the library").
        let papersToImport = linkedPapersMissingFromLibrary(inFiles: siteFiles, teamID: animationTeamID)
        var linkedPaperWorkID: String? = nil
        if !papersToImport.isEmpty {
            let count = papersToImport.count
            if importsLinkedPapers {
                linkedPaperWorkID = startImportingLinkedPapers(papersToImport, cardTitle: animationTitle)
                message += "It links \(count) paper\(count == 1 ? "" : "s") the library did not hold (\(papersToImport.joined(separator: ", "))), now being imported in the background; list_running_ai_work shows the import, and the link opens the paper in Reader once it is in. "
            } else {
                message += "It links \(count) paper\(count == 1 ? "" : "s") the library does not hold (\(papersToImport.joined(separator: ", "))). "
            }
            message += "Next time import a paper before linking it (import_paper_from_url) and link it as https://foreverlm.com/open/source/<source_id>?figure=N, which opens it at that figure. "
        }
        // A link to a source the library holds names that source, not its
        // page on the web (product owner, 2026-12-21: "the links on these
        // concept cards should actually link to sources within foreverlm").
        // ForeverLM opens these in Reader all the same; the answer names the
        // link to write so the card says it wherever it is read.
        let webLinkedSources = Self.webLinkedSources(in: sourceCards)
        if !webLinkedSources.isEmpty {
            let lines = webLinkedSources.map { "\($0["address"] ?? "") is \($0["link"] ?? "")" }
            message += "It links \(webLinkedSources.count == 1 ? "a source" : "\(webLinkedSources.count) sources") the library holds by web address; write each as its ForeverLM link instead (\(lines.joined(separator: "; "))), with ?figure=N, ?page=N, ?q=<words> or ?t=1:35 for a place in it. "
        }
        let unlinkedSources = callerWrotePage
            ? Self.sourcesThePageNeverLinks(sourceIDs: artifact.sourceIDs, files: siteFiles, cards: sourceCards)
            : []
        if !unlinkedSources.isEmpty {
            message += "The page links none of \(unlinkedSources.count == 1 ? "its source" : "\(unlinkedSources.count) of its sources") (\(unlinkedSources.map { "https://foreverlm.com/open/source/\(StudioEntityLink.encode($0))" }.joined(separator: ", "))): where the page names a source (an episode, a study, a book), make the name a link to it. "
        }
        if playerPageWritten {
            message += "A page was written around the \(Self.isConceptPicturePath(siteFiles.dropFirst().first?.path ?? "") ? "picture" : "video"). "
        }
        if isStory { message += "It is a story made of cards: ForeverLM shows its rows, words and map. Change it with edit_card_story. " }
        message += Self.quizSummary(ofHTML: indexHTML)
        if let savedLinks {
            message += " " + Self.conceptLinkSummary(savedLinks)
        }
        // A change the learner asked for is feedback on the explainer: the
        // next daily ones start with it (`ExplainerFeedback`).
        if existing != nil, Self.trimmedOrNil(changeNote) != nil {
            await recordExplainerChange(changeNote, on: artifact)
            message += " The change was kept with the learner's feedback on explainers."
        }

        var payload = savePayload(saved)
        payload["animation_id"] = artifact.id
        payload["section"] = ArtifactSection.animations.rawValue
        payload["sources"] = sourceDescriptors
        payload["player_page_written"] = playerPageWritten
        payload.removeValue(forKey: "unresolved_sources")
        if !sources.unresolved.isEmpty { payload["unresolved_sources"] = sources.unresolved }
        if !sourceCards.unresolved.isEmpty { payload["unresolved_page_links"] = sourceCards.unresolved }
        if !papersToImport.isEmpty { payload["linked_papers_not_in_library"] = papersToImport }
        if let linkedPaperWorkID { payload["linked_papers_work_id"] = linkedPaperWorkID }
        if !webLinkedSources.isEmpty { payload["library_sources_linked_by_web_address"] = webLinkedSources }
        if let savedLinks {
            payload["links"] = savedLinks.map { link -> [String: Any] in
                var entry: [String: Any] = ["relation": link.relation.rawValue, "title": link.title ?? ""]
                entry["animation_id"] = link.to.map { $0 as Any } ?? NSNull()
                if let why = link.why { entry["why"] = why }
                return entry
            }
        }
        payload["message"] = message + SlideCheck.sentence(for: saved)
        return try jsonString(payload)
    }

    // MARK: Links between concept cards

    /// The cards a `links` argument names, each found by its id, its
    /// foreverlm-site:// address or its exact title. A title no card has yet
    /// is kept as it is: a batch of cards is saved one at a time, so the
    /// first ones name cards still to come, and the link joins the card of
    /// that title once it is saved (`ConceptLinkGraph.target`).
    func resolveConceptLinks(_ rawLinks: [Any], savingTitle: String, existingID: String?) async throws -> [ConceptLink] {
        let cards = try await notebookFileStorage.loadArtifacts(notebookID: nil)
            .filter { $0.isAnimation && !TeamContentIdentity.isDraftArtifactID($0.id) }
        let titles = Dictionary(cards.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let ownKey = ConceptLinkGraph.titleKey(savingTitle)
        var links: [ConceptLink] = []
        var seen = Set<String>()
        for (index, entry) in rawLinks.enumerated() {
            guard let object = entry as? [String: Any] else {
                throw MCPError.invalidInput("links[\(index)] must be an object with to and relation.")
            }
            guard let token = Self.trimmedOrNil(object["to"] as? String) else {
                throw MCPError.invalidInput("links[\(index)].to is required: the other card's animation_id from list_animations, or its exact title when it is saved later.")
            }
            let rawRelation = Self.trimmedOrNil(object["relation"] as? String) ?? ConceptLink.Relation.worksWith.rawValue
            guard let relation = ConceptLink.Relation.parse(rawRelation) else {
                throw MCPError.invalidInput("links[\(index)].relation \u{2018}\(rawRelation)\u{2019} is not one of: \(ConceptLink.Relation.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            let why = Self.trimmedOrNil(object["why"] as? String).map { String($0.prefix(200)) }
            let id = LinkedPage.localSiteID(fromURLString: token) ?? token
            var link = ConceptLink(to: nil, title: token, relation: relation, why: why)
            if let title = titles[id] {
                link.to = id
                link.title = title
            } else if let found = ConceptLinkGraph.target(of: link, titles: titles) {
                link.to = found
                link.title = titles[found]
            }
            if let to = link.to, to == existingID {
                throw MCPError.invalidInput("links[\(index)] names this card itself; a card links to other cards.")
            }
            if link.to == nil, ConceptLinkGraph.titleKey(token) == ownKey {
                throw MCPError.invalidInput("links[\(index)] names this card\u{2019}s own title; a card links to other cards.")
            }
            guard seen.insert(link.to ?? ConceptLinkGraph.titleKey(token)).inserted else { continue }
            links.append(link)
        }
        return links
    }

    /// The links a save kept, in a sentence for the caller.
    static func conceptLinkSummary(_ links: [ConceptLink]) -> String {
        guard !links.isEmpty else { return "It links to no other card." }
        let found = links.filter { $0.to != nil }
        let waiting = links.filter { $0.to == nil }
        var parts: [String] = []
        if !found.isEmpty {
            parts.append("It links to \(found.count) card\(found.count == 1 ? "" : "s"): " + found.map { "\($0.relation.rawValue) \u{2018}\($0.title ?? "")\u{2019}" }.joined(separator: "; ") + ".")
        }
        if !waiting.isEmpty {
            parts.append("\(waiting.count) link\(waiting.count == 1 ? " waits" : "s wait") for a card not saved yet (" + waiting.map { "\u{2018}\($0.title ?? "")\u{2019}" }.joined(separator: ", ") + "); \(waiting.count == 1 ? "it joins" : "each joins") the card of that title once it is saved.")
        }
        return parts.joined(separator: " ")
    }

    // MARK: list_animations

    /// Every animation, or only those about one source. The source may be
    /// named the way `sources` names one: an id, a unique prefix, a
    /// `foreverlm://source/<id>` link, or a web address the library holds.
    func listAnimations(sourceID rawSourceID: String?, notebookID: String? = nil) async throws -> String {
        // notebook_id: only the animations filed in that notebook — its home
        // or a link (`NotebookMembership`); explaining one of its sources is
        // not enough.
        let notebook = try await notebookMembershipForListing(notebookID: notebookID)
        var scopedSourceID: String? = nil
        if let token = Self.trimmedOrNil(rawSourceID) {
            let found = try resolveAnimationSources([token])
            guard let resolved = found.resolved.first else {
                throw MCPError.invalidInput("No library source answers to \(token). Pass a source id from list_sources or search_sources_semantic, a foreverlm://source/<id> link, or a web address the library holds.")
            }
            scopedSourceID = resolved
        }
        let screenScope = screenRecordScope()
        let everyCard = try await notebookFileStorage.loadArtifacts(notebookID: nil)
            .filter { $0.isAnimation && !TeamContentIdentity.isDraftArtifactID($0.id) }
        let made = everyCard
            .filter { scopedSourceID == nil || $0.sourceIDs.contains(scopedSourceID!) }
            .filter { notebook?.contains($0) ?? true }
            // Screen record mode (admin only); nil scope keeps every one.
            .filter { artifact in screenScope.map { screenRecordAllowsArtifact(artifact, scope: $0) } ?? true }
            // One source's cards come in the order they were made, the order
            // they explain it in (`ConceptOrder`); every card, the latest
            // changed first.
            .sorted { scopedSourceID == nil ? $0.updatedAt > $1.updatedAt : ConceptOrder.madeBefore(ConceptCardRef($0), ConceptCardRef($1)) }
        // The learner's own order for that source's cards, where they chose
        // one (`reorder_concept_cards`, or Move Earlier / Move Later).
        let chosenOrder = scopedSourceID.flatMap { ConceptOrderStore.stored()[ConceptOrder.key(for: $0)] }
        let animations: [ArtifactRecord]
        if let chosenOrder {
            let byID = Dictionary(made.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            animations = ConceptOrder.arranged(made.map(ConceptCardRef.init), as: chosenOrder).compactMap { byID[$0.id] }
        } else {
            animations = made
        }
        let walked = try await notebookFileStorage.artifactIDsWithWalkthroughs()
        // The set each card is filed in (`save_concept_set`, or Add to Set).
        let sets = ConceptSetStore.stored()
        var setOfCard: [String: ConceptSet] = [:]
        for set in sets {
            for cardID in set.cardIDs { setOfCard[cardID.lowercased()] = set }
        }
        // The cards each one works with, both the links it makes and those
        // other cards make to it.
        let cardTitles = Dictionary(everyCard.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let manifests = await notebookFileStorage.conceptManifests(of: everyCard.map(\.id))
        var entries: [[String: Any]] = []
        for artifact in animations {
            var entry = artifactPayload(artifact)
            entry["has_walkthrough"] = walked.contains(artifact.id)
            let neighbours = ConceptLinkGraph.neighbours(of: artifact.id, manifests: manifests, titles: cardTitles)
            if !neighbours.isEmpty {
                entry["links"] = neighbours.map { neighbour -> [String: Any] in
                    var link: [String: Any] = ["animation_id": neighbour.id, "title": neighbour.title, "relation": neighbour.label.lowercased()]
                    if let why = neighbour.why { link["why"] = why }
                    return link
                }
            }
            entry["url"] = artifact.linkedURL.map { $0 as Any } ?? NSNull()
            entry["sources"] = try animationSourceDescriptors(for: artifact.sourceIDs)
            if let set = setOfCard[artifact.id.lowercased()] {
                entry["set"] = ["set_id": set.id, "name": set.name]
            }
            if let copy = try? await notebookFileStorage.artifactMarkdown(artifact.id).markdown, !copy.isEmpty {
                entry["summary"] = String(copy.prefix(280))
            }
            entries.append(entry)
        }
        var scope: [String: Any] = ["scope": scopedSourceID == nil ? (notebook == nil ? "library" : "notebook") : "source"]
        if let notebook { scope["notebook_id"] = notebook.notebookID }
        if let scopedSourceID {
            scope["source_id"] = scopedSourceID
            scope["source_title"] = try animationSourceDescriptors(for: [scopedSourceID]).first?["title"] ?? scopedSourceID
            scope["order"] = chosenOrder == nil ? "made" : "chosen"
        }
        var payload: [String: Any] = scope
        payload["animation_count"] = entries.count
        payload["animations"] = entries
        if scopedSourceID == nil, notebook == nil, !sets.isEmpty {
            let held = Set(everyCard.map { $0.id.lowercased() })
            payload["sets"] = sets.enumerated().map { index, set -> [String: Any] in
                ["set_id": set.id, "name": set.name, "position": index + 1,
                 "animation_ids": set.cardIDs.filter { held.contains($0.lowercased()) },
                 "opens_from": set.opensFrom.filter { held.contains($0.lowercased()) }]
            }
        }
        payload["guidance"] = "Each animation is a moving explanation of the sources listed under sources, kept in the library (its url is the library address the app plays it from) and listed in the app's Animations section. read_doc with its id returns the description and the page's text; read_site_file with its id lists or reads its files; save_animation with animation set to its id changes only the files passed. An animation is a read-only page here — write_doc and edit_doc refuse it. has_walkthrough says whether the chat can walk the learner through it step by step (get_walkthrough / save_walkthrough with animation set to its id). links lists the animated slides it works with and how they stand to it (builds on, leads to, works with, close-up of, close-up); save_animation's links changes them."
        return try jsonString(payload)
    }

    // MARK: A card's page in another app's browser

    /// What a concept card's page shows around the picture where it is
    /// opened at its address on this Mac (`ConceptCardCaption`): its words,
    /// its sources by name, and its place in its set, or among the cards
    /// about its first source where it is in no set. Nil for a site that is
    /// not a concept card of the learner's, and when there is nothing to add.
    func conceptCardCaption(siteID: String) async -> ConceptCardCaption? {
        let key = siteID.lowercased()
        guard let cards = try? await notebookFileStorage.loadArtifacts(notebookID: nil)
            .filter({ $0.isAnimation && !TeamContentIdentity.isDraftArtifactID($0.id) }),
            let card = cards.first(where: { LinkedPage.localSiteID(fromURLString: $0.linkedURL)?.lowercased() == key }) else { return nil }
        let own = cards.filter { $0.teamID == card.teamID }
        var place: ConceptCardCaption.Place?
        let byID = Dictionary(own.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        if card.teamID == nil, let set = ConceptSets.home(of: card.id, in: ConceptSetStore.stored()) {
            let inSet = set.cardIDs.compactMap { byID[$0.lowercased()]?.id }
            if inSet.count > 1, let index = inSet.firstIndex(of: card.id) {
                place = ConceptCardCaption.Place(
                    name: set.name, number: index + 1, count: inSet.count,
                    previousID: index > 0 ? inSet[index - 1] : nil,
                    nextID: index + 1 < inSet.count ? inSet[index + 1] : nil
                )
            }
        }
        let descriptors = (try? animationSourceDescriptors(for: card.sourceIDs)) ?? []
        let sources = descriptors.compactMap { descriptor -> ConceptCardCaption.Source? in
            guard let id = descriptor["id"] as? String, let title = descriptor["title"] as? String, title != id else { return nil }
            return ConceptCardCaption.Source(id: id, title: title)
        }
        if place == nil,
           let among = ConceptOrder.place(of: card.id, in: own.map(ConceptCardRef.init), chosen: ConceptOrderStore.stored()) {
            place = ConceptCardCaption.Place(
                name: sources.first { $0.id == among.sourceID }?.title ?? card.title,
                number: among.index + 1, count: among.count,
                previousID: among.previous, nextID: among.next
            )
        }
        let caption = ConceptCardCaption(
            title: card.title.isEmpty ? ArtifactKind.animation.label : card.title,
            point: await notebookFileStorage.conceptPoint(of: card.id),
            sources: sources,
            place: place
        )
        return caption.isEmpty ? nil : caption
    }

    // MARK: save_concept_set

    /// Makes, changes or deletes a set of the learner's concept cards
    /// (`ConceptSet`): a named run of cards in a chosen order, across
    /// sources. The sets are the learner's own (a synced Setting each), so
    /// only their own cards are filed.
    func saveConceptSet(
        setID rawSetID: String?,
        name rawName: String?,
        animationIDs rawHandles: [String]?,
        position: Int?,
        opensFrom rawOpeners: [String]? = nil
    ) async throws -> String {
        let name = rawName.map(ConceptSets.cleanName)
        if let name, name.isEmpty {
            throw MCPError.invalidInput("name is empty. Pass a few words naming what the set's cards teach, or leave name out to keep the set's name.")
        }
        if let position, position < 1 {
            throw MCPError.invalidInput("position counts from 1, the first set.")
        }
        let token = Self.trimmedOrNil(rawSetID)
        guard token != nil || (name != nil && rawHandles?.isEmpty == false) else {
            throw MCPError.invalidInput("To make a set pass name and animation_ids (at least one card). To change a set pass its set_id, from list_animations' sets.")
        }
        let cards = try await notebookFileStorage.loadArtifacts(notebookID: nil)
            .filter { $0.isAnimation && $0.teamID == nil && !TeamContentIdentity.isDraftArtifactID($0.id) }
        let byID = Dictionary(cards.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        let openers = try rawOpeners.map { handles in
            try handles.map { raw -> String in
                guard let handle = Self.siteHandle(raw)?.lowercased(), let card = byID[handle] else {
                    throw MCPError.invalidInput("\(raw) in opens_from is not an animated slide of the learner's own; nothing was changed.")
                }
                return card.id
            }
        }
        var named: [String]? = nil
        if let rawHandles {
            var ids: [String] = []
            var seen = Set<String>()
            var unknown: [String] = []
            for raw in rawHandles {
                guard let handle = Self.siteHandle(raw)?.lowercased(), let card = byID[handle] else {
                    unknown.append(raw)
                    continue
                }
                guard seen.insert(handle).inserted else {
                    throw MCPError.invalidInput("\(raw) is named twice in animation_ids. Name each card once, in the order they should be learned.")
                }
                ids.append(card.id)
            }
            guard unknown.isEmpty else {
                throw MCPError.invalidInput("Not animated slides of the learner's own: \(unknown.joined(separator: ", ")). Pass animation_ids from list_animations; nothing was changed.")
            }
            named = ids
        }
        enum Outcome {
            case unknownSet([ConceptSet])
            case nameTaken(ConceptSet)
            case opensFromItself(ConceptSet)
            case deleted(ConceptSet, [ConceptSet])
            case kept(String, [ConceptSet], movedFrom: [String])
        }
        let cardsNamed = named
        let outcome: Outcome = await MainActor.run {
            let store = ConceptSetStore.shared
            store.reload()
            var sets = store.sets
            let targetID: String
            if let token {
                let key = ConceptSets.key(for: token)
                let byName = sets.filter { $0.name.compare(token, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
                guard let found = sets.first(where: { $0.id == key }) ?? (byName.count == 1 ? byName.first : nil) else {
                    return .unknownSet(sets)
                }
                if let cardsNamed, cardsNamed.isEmpty {
                    _ = store.keep(sets.filter { $0.id != found.id }, summary: "Deleted the set \u{201C}\(found.name)\u{201D}")
                    return .deleted(found, store.sets)
                }
                targetID = found.id
            } else {
                let wanted = name ?? ""
                if let taken = sets.first(where: { $0.name.compare(wanted, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
                    return .nameTaken(taken)
                }
                let made = ConceptSet(id: ConceptSets.newID(), name: wanted, cardIDs: [], position: ConceptSets.nextPosition(in: sets))
                sets.append(made)
                targetID = made.id
            }
            if let name {
                sets = sets.map { set in
                    var changed = set
                    if set.id == targetID { changed.name = name }
                    return changed
                }
            }
            var movedFrom: [String] = []
            if let cardsNamed {
                let moving = Set(cardsNamed.map { $0.lowercased() })
                movedFrom = sets.filter { $0.id != targetID && $0.cardIDs.contains { moving.contains($0.lowercased()) } }.map(\.name)
                sets = ConceptSets.setting(cardsNamed, as: targetID, in: sets)
            }
            if let openers, let at = sets.firstIndex(where: { $0.id == targetID }) {
                sets[at].opensFrom = openers
                let own = Set(sets[at].cardIDs.map { $0.lowercased() })
                if openers.contains(where: { own.contains($0.lowercased()) }) { return .opensFromItself(sets[at]) }
            }
            if let position {
                sets = ConceptSets.placing(targetID, at: position - 1, in: sets)
            }
            _ = store.keep(sets, summary: "Saved the set \u{201C}\(sets.first { $0.id == targetID }?.name ?? "")\u{201D}")
            AppModelBridge.studio?.moveConceptsIntoDecksSoon()
            return .kept(targetID, store.sets, movedFrom: movedFrom)
        }
        await PreferenceStore.flushPendingWrites()
        func listing(_ sets: [ConceptSet]) -> [[String: Any]] {
            sets.enumerated().map { index, set in
                ["set_id": set.id, "name": set.name, "position": index + 1,
                 "card_count": set.cardIDs.filter { byID[$0.lowercased()] != nil }.count]
            }
        }
        switch outcome {
        case .unknownSet(let sets):
            let known = sets.map { "\($0.name) (\($0.id))" }.joined(separator: "; ")
            throw MCPError.invalidInput("No set answers to \(token ?? ""). \(known.isEmpty ? "There are no sets yet: leave set_id out and pass name and animation_ids to make one." : "The sets are: \(known).")")
        case .nameTaken(let set):
            throw MCPError.invalidInput("A set called \(set.name) already exists. Pass set_id \(set.id) to change it, or another name for a new set; nothing was changed.")
        case .opensFromItself(let set):
            throw MCPError.invalidInput("\(set.name) can not open from one of its own cards: opens_from names cards in other sets. Nothing was changed.")
        case .deleted(let set, let sets):
            return try jsonString([
                "deleted": true,
                "set_id": set.id,
                "name": set.name,
                "sets": listing(sets),
                "message": "The set is deleted. Its cards stay in Slides, in no set.",
            ] as [String: Any])
        case .kept(let setID, let sets, let movedFrom):
            guard let index = sets.firstIndex(where: { $0.id == setID }) else {
                // Every card it held is gone from the library, so no row was kept.
                throw MCPError.invalidInput("The set holds no card of the learner's, so it was not kept. Pass animation_ids from list_animations.")
            }
            let set = sets[index]
            var payload: [String: Any] = [
                "set_id": set.id,
                "name": set.name,
                "position": index + 1,
                "cards_in_order": set.cardIDs.compactMap { byID[$0.lowercased()] }.map { card -> [String: Any] in
                    ["animation_id": card.id, "title": card.title, "open_url": ConceptCardLink.address(card.id)]
                },
                "sets": listing(sets),
                "message": "Kept. Slides lists the set under its name with these cards in this order, ahead of the cards in no set, and One by One goes through them that way, on the Mac; the set follows the learner's account.",
            ]
            if !movedFrom.isEmpty { payload["moved_out_of"] = movedFrom }
            if !set.opensFrom.isEmpty { payload["opens_from"] = set.opensFrom }
            return try jsonString(payload)
        }
    }

    // MARK: get_concept_web, edit_concept_web, undo_concept_web

    /// The learner's own concept cards, by id in lower case: the cards a set
    /// may hold.
    private func ownConceptCards() async throws -> [String: ArtifactRecord] {
        let cards = try await notebookFileStorage.loadArtifacts(notebookID: nil)
            .filter { $0.isAnimation && $0.teamID == nil && !TeamContentIdentity.isDraftArtifactID($0.id) }
        return Dictionary(cards.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The sets as a web (`ConceptWeb`): with no set, every top set and how
    /// much is under it, and the cards in no set; with one, that set and
    /// every set under it, each with its cards and what each card opens.
    func conceptWebOutline(setID rawSetID: String?, depth: Int?) async throws -> String {
        if let depth, depth < 0 { throw MCPError.invalidInput("depth counts the levels under the set: 0 is the set alone.") }
        let cards = try await ownConceptCards()
        let web = ConceptWeb(ConceptSetStore.stored(), held: Set(cards.keys))
        func card(_ id: String) -> [String: Any] {
            var entry: [String: Any] = ["animation_id": id, "title": cards[id.lowercased()]?.title ?? id]
            let opened = web.opened(from: id).map(\.id)
            if !opened.isEmpty { entry["opens"] = opened }
            return entry
        }
        guard let token = Self.trimmedOrNil(rawSetID) else {
            let loose = cards.values.filter { web.home(of: $0.id) == nil }.sorted { ConceptOrder.madeBefore(ConceptCardRef($0), ConceptCardRef($1)) }
            return try jsonString([
                "card_count": cards.count,
                "set_count": web.sets.count,
                "top_sets": web.top.map { set -> [String: Any] in
                    ["set_id": set.id, "name": set.name, "card_count": set.cardIDs.count, "cards_deeper": web.deeperCount(under: set.id)]
                },
                "not_in_a_set": loose.map { ["animation_id": $0.id, "title": $0.title, "source_ids": $0.sourceIDs] as [String: Any] },
                "changes_to_undo": ConceptSetStore.changes().map { ["edit_id": $0.id, "summary": $0.summary, "at": ISO8601DateFormatter().string(from: $0.at)] },
            ] as [String: Any])
        }
        let byName = web.sets.filter { $0.name.compare(token, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        guard let set = web.set(token) ?? (byName.count == 1 ? byName.first : nil) else {
            throw MCPError.invalidInput("No set answers to \(token). Call get_concept_web without set_id for the top sets.")
        }
        let rows = web.outline(of: set.id)
        let shown = rows.filter { row in depth.map { row.level <= $0 } ?? true }
        var payload: [String: Any] = [
            "set_id": set.id,
            "name": set.name,
            "sets": shown.map { row -> [String: Any] in
                var entry: [String: Any] = ["set_id": row.set.id, "name": row.set.name, "level": row.level, "opens_from": row.set.opensFrom]
                if let from = row.from { entry["under_card"] = from }
                if row.isRepeat { entry["listed_above"] = true } else { entry["cards"] = row.set.cardIDs.map(card) }
                return entry
            },
        ]
        if let root = web.root(of: set.id), root.id != set.id { payload["top_set"] = ["set_id": root.id, "name": root.name] }
        if shown.count < rows.count { payload["sets_deeper_not_listed"] = rows.count - shown.count }
        return try jsonString(payload)
    }

    /// Makes several changes to the sets together or none of them
    /// (`ConceptWebEdit`); `preview` only says what would come of them.
    func editConceptWeb(changes: [[String: Any]], note: String?, preview: Bool) async throws -> String {
        let cards = try await ownConceptCards()
        let handles: [String: String] = Dictionary(uniqueKeysWithValues: cards.map { ($0.key, $0.value.id) })
        // Decoded again where the sets are changed: a dictionary of Any does
        // not cross to the main actor, its JSON does.
        let data = try JSONSerialization.data(withJSONObject: changes)
        enum Result { case refused(String), done(ConceptWebEditSummary) }
        let result: Result = await MainActor.run {
            let store = ConceptSetStore.shared
            store.reload()
            let before = store.sets
            let asked = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
            do {
                let outcome = try ConceptWebEdit.applying(asked, to: before) { raw in
                    Self.siteHandle(raw).flatMap { handles[$0.lowercased()] }
                }
                let summary = note.flatMap { Self.trimmedOrNil($0) } ?? outcome.log.joined(separator: "; ")
                let edit = preview ? nil : store.keep(outcome.sets, summary: String(summary.prefix(300)))
                if !preview { AppModelBridge.studio?.moveConceptsIntoDecksSoon() }
                return .done(ConceptWebEditSummary(outcome: outcome, before: before, editID: edit?.id))
            } catch let refusal as ConceptWebEdit.Refusal {
                return .refused(refusal.message)
            } catch {
                return .refused(error.localizedDescription)
            }
        }
        switch result {
        case .refused(let why): throw MCPError.invalidInput(why)
        case .done(let done):
            if !preview { await PreferenceStore.flushPendingWrites() }
            let held = Set(cards.keys)
            let web = ConceptWeb(done.outcome.sets, held: held)
            let was = Set(ConceptWeb(done.before, held: held).top.map(\.id))
            func named(_ sets: [ConceptSet]) -> [[String: Any]] { sets.map { ["set_id": $0.id, "name": $0.name] } }
            var payload: [String: Any] = [
                "preview": preview,
                "changes": done.outcome.log,
                "top_sets": web.top.map { set -> [String: Any] in
                    ["set_id": set.id, "name": set.name, "card_count": set.cardIDs.count, "cards_deeper": web.deeperCount(under: set.id)]
                },
                "cards_in_no_set": cards.keys.filter { web.home(of: $0) == nil }.count,
            ]
            if let editID = done.editID { payload["edit_id"] = editID }
            if !preview, !done.outcome.made.isEmpty { payload["set_ids"] = done.outcome.made }
            if !done.outcome.emptied.isEmpty { payload["sets_gone_empty"] = named(done.outcome.emptied) }
            // A set that lost the card it opened from: the caller may not have meant it.
            let risen = web.top.filter { !was.contains($0.id) && !$0.opensFrom.isEmpty }
            if !risen.isEmpty { payload["now_at_the_top"] = named(risen) }
            return try jsonString(payload)
        }
    }

    /// Takes back one change to the sets, the last one unless named.
    func undoConceptWeb(editID: String?) async throws -> String {
        let changes = ConceptSetStore.changes()
        let token = Self.trimmedOrNil(editID)
        guard let change = token.map({ id in changes.first { $0.id == id } }) ?? changes.first else {
            throw MCPError.invalidInput(token == nil ? "There is no change to the sets to undo on this Mac." : "No change to the sets answers to \(token ?? "").")
        }
        guard await MainActor.run(body: { ConceptSetStore.shared.undo(change) }) else {
            throw MCPError.invalidInput("A set in this change (\(change.summary)) was changed again since, and undoing it would lose that. Undo the later change first, or put it right with edit_concept_web. Nothing was changed.")
        }
        await PreferenceStore.flushPendingWrites()
        return try jsonString(["undone": change.id, "summary": change.summary, "sets_restored": change.before.count] as [String: Any])
    }

    private struct ConceptWebEditSummary: Sendable {
        let outcome: ConceptWebEdit.Outcome
        let before: [ConceptSet]
        let editID: String?
    }

    // MARK: reorder_concept_cards

    /// Sets the order of the concept cards about one source: the cards named
    /// lead, as named, and the source's other cards follow as they stand
    /// now. An empty list drops the chosen order, and the cards stand in the
    /// order they were made. The order is the learner's own (a synced
    /// Setting per source, `ConceptOrder.Chosen`), so a team's copy of a card
    /// is not theirs to place.
    func reorderConceptCards(sourceID rawSourceID: String?, animationIDs rawHandles: [String]) async throws -> String {
        guard let token = Self.trimmedOrNil(rawSourceID) else {
            throw MCPError.invalidInput("Pass source_id: the source whose animated slides to put in order, as list_animations takes it.")
        }
        guard let sourceID = try resolveAnimationSources([token]).resolved.first else {
            throw MCPError.invalidInput("No library source answers to \(token). Pass a source id from list_sources or search_sources_semantic, a foreverlm://source/<id> link, or a web address the library holds.")
        }
        let cards = try await notebookFileStorage.loadArtifacts(notebookID: nil)
            .filter { $0.isAnimation && $0.teamID == nil && !TeamContentIdentity.isDraftArtifactID($0.id) }
            .filter { $0.sourceIDs.contains(sourceID) }
        guard !cards.isEmpty else {
            throw MCPError.invalidInput("No animated slide of the learner's is about that source. list_animations with source_id lists a source's cards.")
        }
        let byID = Dictionary(cards.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        var named: [String] = []
        var seen = Set<String>()
        var unknown: [String] = []
        for raw in rawHandles {
            guard let handle = Self.siteHandle(raw)?.lowercased(), let card = byID[handle] else {
                unknown.append(raw)
                continue
            }
            guard seen.insert(handle).inserted else {
                throw MCPError.invalidInput("\(raw) is named twice in animation_ids. Name each card once, in the order they should read.")
            }
            named.append(card.id)
        }
        guard unknown.isEmpty else {
            throw MCPError.invalidInput("Not animated slides of the learner's about that source: \(unknown.joined(separator: ", ")). Pass animation_ids from list_animations with this source_id; nothing was changed.")
        }
        let refs = cards.map(ConceptCardRef.init)
        let placed = named
        let placedKeys = seen
        let outcome: (before: [String], after: [ConceptCardRef], chosen: Bool) = await MainActor.run {
            let store = ConceptOrderStore.shared
            store.reload()
            let before = ConceptOrder.sequence(about: sourceID, in: refs, chosen: store.chosen)
            if placed.isEmpty {
                store.set([], for: sourceID)
            } else {
                // Every card's id is kept, so the order holds whatever is
                // made later: the named ones, then the rest as they stood.
                let rest = before.map(\.id).filter { !placedKeys.contains($0.lowercased()) }
                store.set(placed + rest, for: sourceID)
            }
            let after = ConceptOrder.sequence(about: sourceID, in: refs, chosen: store.chosen)
            return (before.map(\.id), after, store.chosen[ConceptOrder.key(for: sourceID)] != nil)
        }
        await PreferenceStore.flushPendingWrites()
        return try jsonString([
            "source_id": sourceID,
            "source_title": try animationSourceDescriptors(for: [sourceID]).first?["title"] ?? sourceID,
            "order": outcome.chosen ? "chosen" : "made",
            "changed": outcome.before != outcome.after.map(\.id),
            "cards_in_order": outcome.after.map { ref -> [String: Any] in
                ["animation_id": ref.id, "title": ref.title, "open_url": ConceptCardLink.address(ref.id)]
            },
            "message": outcome.chosen
                ? "Kept. Slides, the card's own \u{2039} n of m \u{203A} strip, One by One and list_animations with this source_id all follow this order, on every device signed in to the learner's account. A card made later follows the ones placed here."
                : "The chosen order is dropped: the source's cards stand in the order they were made.",
        ] as [String: Any])
    }

    // MARK: delete_animation

    /// Remove an animation from the library, its files with it.
    func deleteAnimation(animation rawHandle: String) async throws -> String {
        guard let handle = Self.trimmedOrNil(rawHandle) else {
            throw MCPError.invalidInput("animation is required: the animation_id from save_animation or list_animations.")
        }
        guard let existing = try await existingSiteArtifact(handle: handle) else {
            throw MCPError.invalidInput("No animation of yours is named \(handle).")
        }
        guard existing.kind != .slide else {
            throw MCPError.invalidInput("‘\(existing.title)’ is a slide, not an animation; delete_slide deletes it.")
        }
        guard existing.isAnimation else {
            throw MCPError.invalidInput("‘\(existing.title)’ is a Site, not an animation; delete_doc removes a site from the library.")
        }
        try await notebookFileStorage.deleteArtifact(existing.id)
        return try jsonString([
            "status": "deleted",
            "animation_id": existing.id,
            "message": "‘\(existing.title)’ was removed from Animations with its files.",
        ])
    }

    // MARK: Sources

    /// The library sources a `sources` argument names: each token is an id
    /// or a unique prefix (the chat citation rule), a `foreverlm://source/<id>`
    /// link in either scheme, or a web address the library answers to the
    /// way a Doc's reference cards are answered — the address as saved or
    /// normalized, the DOI, the arXiv id.
    func resolveAnimationSources(_ tokens: [String]) throws -> AnimationSources {
        let store = try knowledgeStore()
        var found = AnimationSources()
        for raw in tokens {
            var token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { continue }
            if let range = token.range(of: #"^foreverlm(-dev)?://source/"#, options: .regularExpression) {
                token = String(token[range.upperBound...])
                if let slash = token.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) {
                    token = String(token[..<slash])
                }
            }
            let resolved = try store.resolveSourceID(forLinkToken: token) ?? store.activeSourceID(forReferenceURL: token)
            if let resolved {
                if !found.resolved.contains(resolved) { found.resolved.append(resolved) }
            } else {
                found.unresolved.append(raw)
            }
        }
        return found
    }

    /// `id` and `title` for each source, in the order given; a source the
    /// library no longer holds keeps its id as its title.
    func animationSourceDescriptors(for sourceIDs: [String]) throws -> [[String: Any]] {
        guard !sourceIDs.isEmpty else { return [] }
        let store = try knowledgeStore()
        return try sourceIDs.map { id in
            let article = try store.loadSourceForSync(id)
            let title = article?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            var descriptor: [String: Any] = ["id": id, "title": title.isEmpty ? id : title]
            if let article {
                descriptor["source_type"] = article.sourceType.rawValue
                if !article.url.isEmpty { descriptor["url"] = article.url }
            }
            return descriptor
        }
    }

    // MARK: Sources a card links

    /// The library sources a card's pages link by their web address, in the
    /// order the pages link them: the address written, the source it is, and
    /// the link that names that source wherever the card is read.
    static func webLinkedSources(in cards: SiteSourceCards.Attachment) -> [[String: String]] {
        cards.addresses.compactMap { address in
            guard let card = cards.cards[address] else { return nil }
            return [
                "address": address,
                "source_id": card.sourceID,
                "title": card.title,
                "link": "https://foreverlm.com/open/source/\(StudioEntityLink.encode(card.sourceID))",
            ]
        }
    }

    /// The sources a card is about that none of its pages' links name, by
    /// id or by web address: a card that says "from this episode" in plain
    /// words and leaves the learner no way to it.
    /// A source counts as linked when a page's link resolved to it, or when
    /// its id stands anywhere in the card's own pages and scripts, which
    /// covers a link a script builds and the web form of a source link.
    static func sourcesThePageNeverLinks(sourceIDs: [String], files: [SiteFile], cards: SiteSourceCards.Attachment) -> [String] {
        let linked = Set(cards.cards.values.map(\.sourceID))
        let text = files
            .filter { !SiteSourceCards.isGenerated($0.path) && (SiteSourceCards.isHTML($0.path) || $0.path.lowercased().hasSuffix(".js")) }
            .compactMap { String(data: $0.data, encoding: .utf8) }
            .joined(separator: "\n")
        return sourceIDs.filter { !linked.contains($0) && !text.contains($0) }
    }

    // MARK: Papers a card links

    /// The papers a card's pages link by their own web address, each once, in
    /// the order the pages link them, as the address to import: the link
    /// without the place inside the paper it points at (a fragment, the
    /// publisher's page for one figure). What counts as a paper is what the importers
    /// count (`looksLikeScholarlyPaper`): an address that carries a DOI, an
    /// arXiv, bioRxiv, PubMed or PubMed Central id, or is a PDF. Every other
    /// link stays the link it is.
    static func linkedPaperAddresses(inFiles files: [SiteFile]) -> [String] {
        var addresses: [String] = []
        var seen = Set<String>()
        for file in files where SiteSourceCards.isHTML(file.path) && !SiteSourceCards.isGenerated(file.path) {
            guard let html = String(data: file.data, encoding: .utf8) else { continue }
            for link in SiteSourceCards.webAddresses(inHTML: html) {
                let address = paperAddress(ofLink: link)
                guard StudioViewModel.looksLikeScholarlyPaper(url: address) else { continue }
                let key = PaperService.extractDOI(from: address).map { PaperService.unversionedDOI($0) }
                    ?? URLNormalizer.normalize(address)
                if seen.insert(key).inserted { addresses.append(address) }
            }
        }
        return addresses
    }

    /// A link to a paper as the paper's own address.
    static func paperAddress(ofLink link: String) -> String {
        let page = PaperService.paperAddress(ofFigurePage: link) ?? link
        guard var components = URLComponents(string: page), components.fragment != nil else { return page }
        components.fragment = nil
        return components.string ?? page
    }

    /// The papers a card links that no active source answers to, in the
    /// learner's library or the card's team's.
    func linkedPapersMissingFromLibrary(inFiles files: [SiteFile], teamID: String?) -> [String] {
        guard let store = try? knowledgeStore() else { return [] }
        return Self.linkedPaperAddresses(inFiles: files).filter { address in
            store.activeSourceID(forReferenceURL: address) == nil
                && teamID.flatMap({ store.activeSourceID(forReferenceURL: address, teamID: $0) }) == nil
        }
    }

    /// The addresses being imported for a card right now, so a run of cards
    /// that link one paper downloads it once.
    private static let linkedPapersBeingImported = OSAllocatedUnfairLock(initialState: Set<String>())

    /// Imports the papers a card links, one after another, as background
    /// work the save's answer names: each exactly as `import_paper_from_url`
    /// imports it, so it lands with its PDF and is read by the models after,
    /// a paper the publisher blocks lands as PDF needed, and one the library
    /// turns out to hold (under another address, or archived) is left as it
    /// is. Returns the work's id.
    func startImportingLinkedPapers(_ addresses: [String], cardTitle: String) -> String {
        MCPRunningWork.shared.startBackground(
            tool: "import_paper_from_url",
            about: "papers linked by the animated slide \(cardTitle)"
        ) { [self] in
            // Started inside the save's hold of the library, which this
            // outlives: every stretch here takes the gate itself.
            await MCPStoreGateHold.$current.withValue(nil) {
                for address in addresses {
                    if Task.isCancelled { break }
                    guard Self.linkedPapersBeingImported.withLock({ $0.insert(address).inserted }) else { continue }
                    do {
                        if case .staged(let staged) = try await stagePaperFromURL(address, title: nil) {
                            _ = try await readStagedPaperInBackground(staged, tool: "import_paper_from_url", approvedSpendUSD: nil)
                        }
                    } catch {
                        logger.warning("The paper an animated slide links was not imported (\(address, privacy: .public)): \(error.localizedDescription, privacy: .public)")
                    }
                    Self.linkedPapersBeingImported.withLock { _ = $0.remove(address) }
                }
                NotificationCenter.default.post(name: .foreverLMDataDidChange, object: nil)
            }
        }
    }

    // MARK: Files

    /// The `files` entries split by how their bytes arrive: inline (`content`,
    /// `content_base64`), which `inlineSiteFiles` parses, and `local_path`,
    /// read from this Mac. An entry naming both is refused.
    static func splitAnimationFiles(_ rawFiles: [Any]?) throws -> (inline: [Any], local: [[String: Any]]) {
        var inline: [Any] = []
        var local: [[String: Any]] = []
        for (index, entry) in (rawFiles ?? []).enumerated() {
            guard let object = entry as? [String: Any] else {
                throw MCPError.invalidInput("files[\(index)] must be an object with path and content (text), content_base64 (bytes) or local_path (a file on this Mac).")
            }
            if let localPath = object["local_path"] as? String, !localPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard object["content"] == nil, object["content_base64"] == nil else {
                    throw MCPError.invalidInput("files[\(index)]: pass local_path alone, or content / content_base64, not both.")
                }
                local.append(object)
            } else {
                inline.append(object)
            }
        }
        return (inline, local)
    }

    /// One file read from this Mac: the path it is served under (the entry's
    /// `path`, or the file's own name) and its bytes. A directory, a missing
    /// file or one bigger than an animation can be is refused by name.
    /// `validate` is the client-path check every file-taking tool applies
    /// (`validateClientProvidedPath`: library, Desktop, Documents and Downloads
    /// only; never a credential store). Without it a local_path would be read
    /// with no check beyond "exists and is not a folder", and a connector could
    /// save ~/.ssh/id_ed25519 as a site file.
    static func localSiteFile(
        _ entry: [String: Any],
        validate: (String) throws -> URL = { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) },
        read: @Sendable (String) throws -> Data
    ) throws -> SiteFile {
        let rawLocal = (entry["local_path"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawLocal.isEmpty else {
            throw MCPError.invalidInput("local_path is empty; pass the file's path on this Mac.")
        }
        let localURL = try validate(rawLocal)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: localURL.path, isDirectory: &isDirectory) else {
            throw MCPError.invalidInput("local_path \(rawLocal) is not a file on this Mac.")
        }
        guard !isDirectory.boolValue else {
            throw MCPError.invalidInput("local_path \(rawLocal) is a folder; pass each file on its own.")
        }
        let rawPath = (entry["path"] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? localURL.lastPathComponent
        guard let path = LocalSite.normalizePath(rawPath) else {
            throw MCPError.invalidInput("‘\(rawPath)’ is not a file path an animation can serve: relative, forward slashes, letters, digits, dots, hyphens and underscores, no dot segments. Pass path beside local_path to name it.")
        }
        let data: Data
        do {
            data = try read(localURL.path)
        } catch {
            throw MCPError.invalidInput("local_path \(rawLocal) could not be read: \(error.localizedDescription)")
        }
        guard data.count <= LocalSite.maxBytes else {
            throw MCPError.invalidInput("\(path) is \(data.count / 1_000_000) MB; an animation kept in the library can be at most \(LocalSite.maxBytes / 1_000_000) MB in all, so it syncs through iCloud with the record. Render the video smaller or shorter.")
        }
        return SiteFile(path: path, data: data)
    }

    static func isAnimationVideoPath(_ path: String) -> Bool {
        animationVideoExtensions.contains((path as NSString).pathExtension.lowercased())
    }

    /// Pictures a concept card can be on its own.
    static let conceptPictureExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "svg"]

    static func isConceptPicturePath(_ path: String) -> Bool {
        conceptPictureExtensions.contains((path as NSString).pathExtension.lowercased())
    }

    /// The page written around a lone picture: the picture as large as the
    /// window allows and its title under it, no other words. A fixed
    /// template; the caller's words are escaped as text.
    /// One part of a lone picture to cover in its quiz: its question and
    /// where it sits, as fractions of the picture's width and height from the
    /// top left.
    struct ConceptPicturePart: Equatable {
        let question: String
        let x: Double, y: Double, width: Double, height: Double
    }

    static let maximumPictureParts = 12

    /// How a page ForeverLM wrote around a lone picture is known again.
    static let conceptPictureMarker = "<div class=\"pic\">"

    static func conceptPictureParts(_ raw: [Any]?) throws -> [ConceptPicturePart] {
        guard let raw, !raw.isEmpty else { return [] }
        guard raw.count <= maximumPictureParts else {
            throw MCPError.invalidInput("A picture takes at most \(maximumPictureParts) parts; quiz the 2–5 that carry the idea.")
        }
        return try raw.enumerated().map { offset, entry in
            let n = offset + 1
            guard let object = entry as? [String: Any] else { throw MCPError.invalidInput("picture_parts[\(n)] must be an object: {question, x, y, width, height}.") }
            let question = (object["question"] as? String ?? "").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            func number(_ key: String) -> Double? { (object[key] as? NSNumber)?.doubleValue }
            guard !question.isEmpty else { throw MCPError.invalidInput("picture_parts[\(n)] needs a question: what the learner should recall about the part it covers.") }
            guard let x = number("x"), let y = number("y"), let width = number("width"), let height = number("height"),
                  x >= 0, y >= 0, width > 0, height > 0, x + width <= 1.0001, y + height <= 1.0001 else {
                throw MCPError.invalidInput("picture_parts[\(n)] needs x, y, width and height as fractions of the picture (0 to 1, from its top left), inside the picture.")
            }
            return ConceptPicturePart(question: question, x: x, y: y, width: width, height: height)
        }
    }

    /// `html` with `data-recall-intro` on its body, unless the page already
    /// carries one; unchanged when it has no body tag.
    static func addingQuizIntro(_ intro: String, to html: String) -> String {
        guard !html.contains("data-recall-intro"),
              let body = html.range(of: #"<body\b"#, options: [.regularExpression, .caseInsensitive]) else { return html }
        var out = html
        out.replaceSubrange(body, with: "<body data-recall-intro=\"\(intro.htmlEscaped)\"")
        return out
    }

    /// What the result says of the concept's quiz, so the caller knows what
    /// the learner will be asked: the parts it marks, or how to add them.
    static func quizSummary(ofHTML html: String) -> String {
        let parts = SiteRecallFigures.figures(inHTML: html, page: LocalSite.entryFile)
        guard !parts.isEmpty else {
            return "It has no quiz yet: mark the 2–5 parts that carry the idea, each with an id and data-recall=\"<its question>\" (for a lone picture, pass picture_parts), and pass quiz_intro."
        }
        let hasIntro = html.contains("data-recall-intro")
        let list = parts.enumerated().map { "\($0.offset + 1). \($0.element.question)" }.joined(separator: " ")
        return "Its quiz covers \(parts.count) part\(parts.count == 1 ? "" : "s") in this order: \(list)" + (hasIntro ? "" : " It has no opening question; pass quiz_intro.")
    }

    static func conceptPictureHTML(title: String, picturePath: String, intro: String = "", parts: [ConceptPicturePart] = []) -> String {
        let escapedTitle = title.htmlEscaped
        func percent(_ value: Double) -> String { String(format: "%.3f%%", value * 100) }
        let partTags = parts.enumerated().map { offset, part in
            "\n      <div class=\"part\" id=\"part-\(offset + 1)\" data-recall=\"\(part.question.htmlEscaped)\" style=\"left:\(percent(part.x));top:\(percent(part.y));width:\(percent(part.width));height:\(percent(part.height))\"></div>"
        }.joined()
        let introAttribute = intro.isEmpty ? "" : " data-recall-intro=\"\(intro.htmlEscaped)\""
        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escapedTitle)</title>
        <style>
          :root { color-scheme: light dark; }
          html, body { height: 100%; }
          body { margin: 0; font: 14px/1.4 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; background: Canvas; color: CanvasText; }
          main { box-sizing: border-box; height: 100%; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 12px; padding: 24px; }
          .pic { position: relative; display: inline-block; max-width: 100%; }
          img { display: block; max-width: 100%; max-height: calc(100vh - 80px); object-fit: contain; border-radius: 10px; }
          .part { position: absolute; }
          p { margin: 0; opacity: 0.7; text-align: center; }
        </style>
        </head>
        <body\(introAttribute)>
          <main>
            <div class="pic">
              <img src="\(picturePath.htmlEscaped)" alt="\(escapedTitle)">\(partTags)
            </div>
            <p>\(escapedTitle)</p>
          </main>
        </body>
        </html>
        """
    }

    /// The page written around a lone video: its title, the description as a
    /// lede, and a player that loops. A fixed template, so nothing here is a
    /// judgement about the content; the caller's words are escaped as text.
    static func animationPlayerHTML(title: String, description: String, videoPath: String) -> String {
        let escapedTitle = title.htmlEscaped
        let lede = description.isEmpty ? "" : "\n    <p class=\"lede\">\(description.htmlEscaped)</p>"
        let type = Self.videoMIMEType(forPath: videoPath).map { " type=\"\($0)\"" } ?? ""
        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escapedTitle)</title>
        <style>
          :root { color-scheme: light dark; }
          body { margin: 0; font: 15px/1.5 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; background: Canvas; color: CanvasText; }
          main { max-width: 960px; margin: 0 auto; padding: 28px 20px 40px; }
          h1 { font-size: 22px; font-weight: 600; margin: 0 0 6px; }
          .lede { margin: 0 0 18px; opacity: 0.75; }
          video { display: block; width: 100%; max-height: 80vh; background: #000; border-radius: 10px; }
        </style>
        </head>
        <body>
          <main>
            <h1>\(escapedTitle)</h1>\(lede)
            <video controls autoplay loop muted playsinline preload="metadata">
              <source src="\(videoPath.htmlEscaped)"\(type)>
            </video>
          </main>
        </body>
        </html>
        """
    }

    static func videoMIMEType(forPath path: String) -> String? {
        switch (path as NSString).pathExtension.lowercased() {
        case "mp4", "m4v": return "video/mp4"
        case "webm": return "video/webm"
        case "mov": return "video/quicktime"
        default: return nil
        }
    }

    /// The text copy chat, review and search read: the description first,
    /// then what the page says, then the sources by name.
    static func animationTextCopy(description: String, pageText: String, sourceTitles: [String]) -> String {
        var parts: [String] = []
        let trimmedDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedDescription.isEmpty { parts.append(trimmedDescription) }
        let trimmedPage = pageText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPage.isEmpty, trimmedPage != trimmedDescription { parts.append(trimmedPage) }
        let titles = sourceTitles.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !titles.isEmpty { parts.append("About: " + titles.joined(separator: "; ")) }
        return parts.joined(separator: "\n\n")
    }

    /// A stored text copy with the page's text renewed and the description
    /// and sources around it kept. Where the stored copy does not hold the
    /// old page text as one piece, the page's new text is the copy.
    static func animationTextCopy(_ stored: String, replacingPageText old: String, with new: String) -> String {
        let oldText = old.trimmingCharacters(in: .whitespacesAndNewlines)
        let newText = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !oldText.isEmpty else { return newText.isEmpty ? stored : newText }
        let found = SiteSourceEdit.literalRanges(of: oldText, in: stored)
        guard found.count == 1 else { return newText }
        var copy = stored
        copy.replaceSubrange(found[0], with: newText)
        return copy.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
