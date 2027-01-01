import Foundation
import OSLog

/// Publishing a Doc as a page on foreverlm.com. Spec: docs/docs-design.md → Publishing.
extension StudioViewModel {
    /// All pages this account owns, for the Docs list. Publication stays server
    /// state rather than library metadata, so an unavailable projection is an
    /// empty one and never delays the local library.
    func publishedDocStatuses() async -> [String: PublishedDocStatus] {
        guard ManagedAI.isSignedIn else { return [:] }
        do {
            return try await DocPublishing.statuses()
        } catch {
            Logger(subsystem: "com.foreverlm", category: "DocPublishing")
                .info("Published Docs list unavailable: \(error.localizedDescription, privacy: .public)")
            return [:]
        }
    }

    /// Reload the projection into `publishedDocStatuses`. An unavailable
    /// answer keeps what is held rather than emptying it, so a blink of
    /// network does not move every published page back into Docs.
    func refreshPublishedDocStatuses() async {
        guard ManagedAI.isSignedIn else { return }
        do {
            publishedDocStatuses = try await DocPublishing.statuses()
        } catch {
            Logger(subsystem: "com.foreverlm", category: "DocPublishing")
                .info("Published Docs list unavailable: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Publish the stored body, or update the page it already has. The caller
    /// flushes any unsaved draft first so the page and the pane agree.
    func publishDoc(_ artifactID: String, access: DocPageAccess = .keep, slug: String? = nil) async throws -> PublishedDocStatus {
        let snapshot = try await storage.artifactMarkdown(artifactID)
        // Publish sends the body to the library too, not only on idle (generation 2, D44).
        DocBodySync.requestPublish(artifactID)
        guard !snapshot.artifact.isLinked else {
            // The body ForeverLM holds for a Google Doc is a text export, not
            // the document; the page to share is Google's own.
            throw ArtifactError.linkedDocReadOnly(snapshot.artifact.title)
        }
        // A reader outside the app gets the words: block references and
        // embeds as the blocks' text, title links and tags as their words, no
        // block id markers (docs/notes-graph-design.md, "Invariants").
        let markdown = try await storage.docGraphResolvedMarkdown(
            snapshot.markdown,
            teamID: referenceLibraryTeamID(for: snapshot.artifact)
        )
        let status = try await DocPublishing.publish(
            docID: artifactID,
            title: snapshot.artifact.title,
            markdown: markdown,
            access: access,
            slug: slug
        )
        showToast("Published to foreverlm.com")
        return status
    }

    func unpublishDoc(_ artifactID: String) async throws {
        try await DocPublishing.unpublish(docID: artifactID)
        showToast("Unpublished")
    }

    // MARK: - Changing a passage of a Site

    /// The Change action on a selection in an open Site: one passage of the
    /// stored page replaced, every other file kept — the same code as
    /// `replace_site_text`,
    /// so the app and the tool cannot drift (docs/docs-design.md, "Changing a
    /// passage in place"). Returns nil when the change went, or the sentence
    /// to show when it did not: the passage was not found in the page's
    /// source, or appears more than once.
    func replaceSiteText(artifactID: String, pageURL: URL?, find: String, replace: String) async -> String? {
        do {
            _ = try await MCPDataStore().replaceSiteText(
                site: artifactID,
                find: find,
                replace: replace,
                path: pageURL?.absoluteString
            )
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - A Site from a folder

    /// Add Site from Folder…: the learner picks a folder — a walkthrough or
    /// explainer built in Claude or Codex — and every file in it becomes one
    /// Site, through the same code as `save_site`'s folder (the product owner,
    /// 2026-12-08: "we need to have support for integrating these kind of
    /// walkthroughs"). Named by its page's title, or the folder's name; filed
    /// in the space it was added from; opened once saved.
    func addSiteFromFolder(inPageSpace spaceID: String?, in windowState: StudioWindowState?) async {
        let chosen = await FilePanel.open { panel in
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.prompt = "Add Site"
            panel.message = "Choose the folder that holds the site or walkthrough."
        }
        guard let folder = chosen.first else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        do {
            let saved = try await MCPDataStore().saveSiteFiles(
                site: nil, title: nil, html: nil, files: nil,
                repository: nil, repositoryPath: nil, ref: nil,
                chosenFolder: folder,
                removeFiles: [], replaceAll: false,
                homeNotebookID: nil, notebookIDs: [],
                readRepository: nil
            )
            if let spaceID { _ = filePages([saved.artifact.id], inPageSpace: spaceID) }
            revealArtifact(saved.artifact.id, in: windowState)
            let left = saved.skipped.isEmpty ? "" : " · \(saved.skipped.count) file\(saved.skipped.count == 1 ? "" : "s") left out"
            showToast("Added ‘\(saved.artifact.title)’ to Sites\(left)")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    /// Update from Folder: a Site added from a folder is a copy of its files,
    /// so work on the folder afterwards does not reach it on its own. This
    /// reads the folder again — the one remembered on this Mac, or, when
    /// none is or it has gone, one the learner picks — and replaces the
    /// Site's files with it, through the same save `save_site` takes. The
    /// open page reloads once its stored files change.
    func updateSiteFromFolder(artifactID: String) async {
        let remembered = Preferences.value(Prefs.Families.siteFolder.key(artifactID))
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
        var isDirectory: ObjCBool = false
        let folder: URL
        if let remembered, FileManager.default.fileExists(atPath: remembered.path, isDirectory: &isDirectory), isDirectory.boolValue {
            folder = remembered
        } else {
            let chosen = await FilePanel.open { panel in
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.allowsMultipleSelection = false
                panel.prompt = "Update Site"
                panel.message = "Choose the folder that holds this site’s files. ForeverLM remembers it for next time."
                if let remembered { panel.directoryURL = remembered.deletingLastPathComponent() }
            }
            guard let picked = chosen.first else { return }
            folder = picked
        }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        do {
            let saved = try await MCPDataStore().saveSiteFiles(
                site: artifactID, title: nil, html: nil, files: nil,
                repository: nil, repositoryPath: nil, ref: nil,
                chosenFolder: folder,
                removeFiles: [], replaceAll: false,
                homeNotebookID: nil, notebookIDs: [],
                readRepository: nil
            )
            let left = saved.skipped.isEmpty ? "" : " · \(saved.skipped.count) file\(saved.skipped.count == 1 ? "" : "s") left out"
            showToast("Updated ‘\(saved.artifact.title)’ from \(folder.lastPathComponent)\(left)")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    /// The folder this Mac last read a Site from, for the menu's help text.
    func siteFolderPath(artifactID: String) -> String? {
        Preferences.value(Prefs.Families.siteFolder.key(artifactID))
    }

    // MARK: - Recalling a site's figures

    /// A grade a site's page reported for one of its figures
    /// (`LocalSiteServing.recallBridgeScript`): the figure's next review is
    /// scheduled in the site's row (`SiteRecallState`).
    func recordSiteRecall(artifactID: String, page: String, figureID: String, grade: SiteRecallGrade, rests: Bool = false) {
        guard SiteRecallState.record(artifactID: artifactID, page: page, figureID: figureID, grade: grade, rests: rests) else { return }
        siteRecallGeneration += 1
    }

    /// The pages of the library's sites with figures due today, for Memory's
    /// Review: every ForeverLM site, animation or slide not archived whose pages
    /// mark figures with `data-recall`. The files are read off the main actor.
    func siteRecallDue(at now: Date = Date()) async -> [SiteRecallDue] {
        let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        let sites: [(artifactID: String, title: String, folder: URL, state: SiteRecallState, isSlide: Bool, sourceIDs: [String])] = (artifacts + slides.map(\.record)).compactMap { artifact in
            guard artifact.archivedAt == nil, artifact.linkedKind == .foreverlmSite,
                  let siteID = LinkedPage.localSiteID(fromURLString: artifact.linkedURL) else { return nil }
            let folder = root
                .appendingPathComponent("Artifacts", isDirectory: true)
                .appendingPathComponent(siteID, isDirectory: true)
                .appendingPathComponent(KnowledgeStore.localSiteFolderName, isDirectory: true)
            let state = SiteRecallState(storedValue: Preferences.value(Prefs.Families.siteRecall.key(artifact.id)))
            return (artifact.id, artifact.title, folder, state, artifact.kind == .slide, artifact.sourceIDs)
        }
        let due = await Task.detached(priority: .utility) {
            sites.flatMap { site in
                SiteRecallFigures.due(artifactID: site.artifactID, title: site.title, siteDirectory: site.folder, state: site.state, isSlide: site.isSlide, sourceIDs: site.sourceIDs, at: now)
            }
        }.value
        #if os(macOS)
        return due + (await slideSetsDue(at: now))
        #else
        return due
        #endif
    }

    /// When the sources behind never-explained slides were added: the newest are asked first.
    func sourcesAdded(for due: [SiteRecallDue]) -> [String: Date] {
        let wanted = Set(due.lazy.flatMap(\.waiting).filter { $0.due == nil }.flatMap(\.sourceIDs))
        guard !wanted.isEmpty else { return [:] }
        return Dictionary(articles.lazy.filter { wanted.contains($0.id) }.map { ($0.id, $0.dateAdded) }, uniquingKeysWith: { first, _ in first })
    }

    /// Opens a site at the page with its due figures named in the address,
    /// `?recall=<id>,<id>`, so the page's own recall mode hides those.
    /// A story opens at the review of what is due in it, and slides are explained over the window.
    func openSiteRecall(_ due: SiteRecallDue, in windowState: StudioWindowState?) {
        #if os(macOS)
        if due.kind == .slides {
            Task { await explainSlides(due) }
            return
        }
        if due.kind == .set { return explainSlideSet(due) }
        #endif
        guard let siteID = artifacts.first(where: { $0.id == due.artifactID }).flatMap({ LinkedPage.localSiteID(fromURLString: $0.linkedURL) }),
              let url = SiteRecallFigures.recallURL(artifactID: siteID, page: due.page, figureIDs: due.figureIDs) else { return }
        siteRecallRequest = SiteRecallRequest(artifactID: due.artifactID, url: url, kind: due.kind, windowID: (windowState ?? activeWindowState).id)
        revealArtifact(due.artifactID, in: windowState)
    }
}
