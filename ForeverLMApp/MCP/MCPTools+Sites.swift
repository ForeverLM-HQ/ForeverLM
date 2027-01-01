import AppKit
import Foundation
import UniformTypeIdentifiers

// MARK: - Sites: HTML kept in the library

/// `save_site`, `read_site_file` and `replace_site_text`: a folder of HTML,
/// CSS, JavaScript and images becomes a site in the learner's library.
///
/// The product owner (2026-09-09), after a chat asked to "make a site" produced a Doc:
/// "it should also be able to make an arbitrary html site". A site is the
/// author's files served as written, scripts included. Those
/// files live in the library — under the record's folder, synced through the
/// learner's own iCloud inside the Artifact's body asset, and served in the
/// app from `foreverlm-site://<id>/` under a CSP sandbox (the product owner:
/// "data should stay in the user's icloud in general"). The record is a
/// linked page under Sites, like a linked Codex site or Claude artifact: it
/// opens as itself, keeps a text copy for chat, and is read-only here.
///
/// A site is never put on the web. Publishing a copy to sites.foreverlm.com
/// was retired on 2026-10-10 (the product owner: "maybe we shouldn't quite
/// have sites that can be published to the web"): a learner who wants a
/// public link makes a Claude artifact and links it with `link_page`.
///
/// The files can also come from a GitHub repository, read as the learner
/// through the read-only GitHub plugin: ForeverLM reads *from* a repo and
/// records the commit; it never writes *to* one (docs/github-plugin.md).
extension MCPDataStore {

    /// A repository read, as the tests inject it: repository, path, ref → the
    /// files under that path (text only), where they came from, and what was
    /// skipped with the reason.
    typealias SiteRepositoryReader = @Sendable (String, String?, String?) async throws -> SiteRepositoryRead

    struct SiteRepositoryRead: Sendable {
        var files: [SiteFile]
        var source: SiteRepositorySource
        var skipped: [String]
    }

    /// How many files a repository read will fetch one by one before it asks
    /// for a narrower path.
    private static let maxRepositoryFiles = LocalSite.maxFiles

    /// What one save of a site's files did.
    struct SiteSave {
        var artifact: ArtifactRecord
        var created: Bool
        var files: [SiteFile]
        var kept: [String] = []
        var removed: [String] = []
        var skipped: [String] = []
        var repositorySource: SiteRepositorySource?
        var sourceCards = SiteSourceCards.Attachment()
        var teamCopyIDs: [String] = []
    }

    // MARK: save_site

    /// Keep a site in the library: the files are written under the record's
    /// folder and sync through the learner's own iCloud with the record.
    func saveSite(
        site: String?,
        title: String?,
        html: String?,
        files rawFiles: [Any]?,
        repository: String?,
        repositoryPath: String?,
        ref: String?,
        folder: String? = nil,
        removeFiles: [String] = [],
        replaceAll: Bool = false,
        homeNotebookID: String?,
        notebookIDs: [String],
        readRepository: SiteRepositoryReader? = nil
    ) async throws -> String {
        let saved = try await saveSiteFiles(
            site: site, title: title, html: html, files: rawFiles,
            repository: repository, repositoryPath: repositoryPath, ref: ref,
            folder: folder,
            removeFiles: removeFiles, replaceAll: replaceAll,
            homeNotebookID: homeNotebookID, notebookIDs: notebookIDs,
            readRepository: readRepository
        )
        var payload = savePayload(saved)
        let links = await canvasLinks(for: saved)
        payload["message"] = saveMessage(saved, noun: "site", section: "Sites", tool: "save_site") + links.sentence + SlideCheck.sentence(for: saved)
        payload.merge(links.fields) { _, new in new }
        return try jsonString(payload)
    }

    /// The save itself, shared by `save_site` and `replace_site_text`.
    func saveSiteFiles(
        site: String?,
        title: String?,
        html: String?,
        files rawFiles: [Any]?,
        repository: String?,
        repositoryPath: String?,
        ref: String?,
        folder: String? = nil,
        chosenFolder: URL? = nil,
        removeFiles: [String],
        replaceAll: Bool,
        homeNotebookID: String?,
        notebookIDs: [String],
        readRepository: SiteRepositoryReader?,
        allowAnimation: Bool = false
    ) async throws -> SiteSave {
        var existing: ArtifactRecord? = nil
        if let handle = Self.trimmedOrNil(site) {
            guard let found = try await existingSiteArtifact(handle: handle) else {
                throw MCPError.invalidInput("No site of yours is named \(handle). Pass the site_id from save_site or the Sites list, or omit site to make a new one.")
            }
            guard allowAnimation || !found.isAnimation else {
                throw MCPError.invalidInput("‘\(found.title)’ is an animation, not a Site. Change it with save_animation.")
            }
            guard allowAnimation || found.kind != .slide else {
                throw MCPError.invalidInput("‘\(found.title)’ is a slide, not a Site. Change it with save_slides or edit_slide.")
            }
            existing = found
        }

        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression) ?? ""
        let folderPath = Self.trimmedOrNil(folder)
        let fromFolder = folderPath != nil || chosenFolder != nil
        guard !trimmedTitle.isEmpty || existing?.title.isEmpty == false || fromFolder else {
            throw MCPError.invalidInput("title is required for a new site: what the tab and the Sites list call it.")
        }
        var siteTitle = trimmedTitle.isEmpty ? (existing?.title ?? "") : trimmedTitle

        // The files: inline, or read from a repository. Never both. An
        // inline update carries only the files that change; the stored files
        // it does not name are kept from the library, unless `replace_all`.
        // ForeverLM's own generated files are never kept: `SiteSourceCards`
        // remakes them from the pages on every save.
        let hasInline = (html?.isEmpty == false) || !(rawFiles ?? []).isEmpty
        let repositoryName = repository?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var kept: [String] = []
        var removed: [String] = []
        var skipped: [String] = []
        var repositorySource: SiteRepositorySource? = nil
        var siteFiles: [SiteFile]
        var sourceFolder: URL? = nil
        if fromFolder {
            // A folder on this Mac is the whole site, as an export from
            // Claude or Codex is: saving it again replaces every file, so a
            // re-export never leaves a stale script behind.
            guard !hasInline, repositoryName.isEmpty else {
                throw MCPError.invalidInput("Pass the site's files one way: a folder, inline files (html, files), or a repository.")
            }
            // A folder the learner picked in an open panel is theirs to give;
            // one a connector names is held to the client-path roots.
            let folderURL = try chosenFolder ?? validateClientProvidedPath(folderPath ?? "")
            let read = try Self.folderSiteFiles(at: folderURL)
            sourceFolder = folderURL
            siteFiles = read.files
            skipped = read.skipped
            if siteTitle.isEmpty {
                let entry = read.wroteStartPage ? nil : read.files.first { $0.path == LocalSite.entryFile }
                siteTitle = entry.flatMap { String(data: $0.data, encoding: .utf8) }.flatMap(Self.folderPageTitle(ofHTML:))
                    ?? folderURL.lastPathComponent
            }
            if let existing {
                let folderPaths = Set(siteFiles.map(\.path))
                removed = (try await notebookFileStorage.localSiteFilePaths(artifactID: existing.id) ?? [])
                    .filter { !SiteSourceCards.isGenerated($0) && !folderPaths.contains($0) }
            }
        } else if !repositoryName.isEmpty {
            guard !hasInline else {
                throw MCPError.invalidInput("Pass either the files (html, files) or a repository to read them from, not both.")
            }
            let reader = readRepository ?? { try await self.readSiteFilesFromGitHub(repository: $0, path: $1, ref: $2) }
            let read = try await reader(repositoryName, Self.trimmedOrNil(repositoryPath), Self.trimmedOrNil(ref))
            siteFiles = read.files
            repositorySource = read.source
            skipped = read.skipped
            guard siteFiles.contains(where: { $0.path == LocalSite.entryFile }) else {
                let place = read.source.path.map { "\($0) in " } ?? ""
                throw MCPError.invalidInput("No \(LocalSite.entryFile) at the root of \(place)\(repositoryName)\(read.source.ref.map { " at \($0)" } ?? ""). Pass repository_path pointing at the folder that holds the site's \(LocalSite.entryFile).\(skipped.isEmpty ? "" : " Skipped: \(skipped.joined(separator: "; ")).")")
            }
        } else {
            guard hasInline else {
                throw MCPError.invalidInput("Pass the site's files: html for a one-page site, files for several, or repository to read them from GitHub.")
            }
            var stored: [SiteFile] = []
            if let existing { stored = try await notebookFileStorage.localSiteFiles(artifactID: existing.id) ?? [] }
            let merging = existing != nil && !replaceAll
            siteFiles = try Self.inlineSiteFiles(html: html, files: rawFiles, requireEntry: !merging)
            if merging {
                let merge = try Self.mergeStoredSiteFiles(into: &siteFiles, stored: stored, removeFiles: removeFiles)
                kept = merge.kept
                removed = merge.removed
                guard siteFiles.contains(where: { $0.path == LocalSite.entryFile }) else {
                    throw MCPError.invalidInput("The site would have no \(LocalSite.entryFile): pass one as html or as a file named index.html, or leave the stored one out of remove_files.")
                }
            }
        }

        if existing?.kind == .slide { try Self.checkSlide(siteFiles) }

        let filing = try await pageFiling(existing: existing, homeNotebookID: homeNotebookID, notebookIDs: notebookIDs)
        var teamID = existing?.teamID
        if teamID == nil, let existing {
            teamID = try await notebookFileStorage.teamsHoldingArtifact(existing.id).first?.id
        }
        let siteTeamID = teamID ?? filing.teamNotebookIDs.keys.sorted().first
        let sourceCards = await SiteSourceCards.attach(
            to: &siteFiles,
            lookup: { token in await self.siteSourceCard(forToken: token) },
            lookupAddresses: { addresses in
                await self.siteSourceCards(forWebAddresses: addresses, teamID: siteTeamID)
            }
        )
        try Self.checkLocalSiteSize(siteFiles, noun: "site")

        let indexHTML = siteFiles.first(where: { $0.path == LocalSite.entryFile }).flatMap { String(data: $0.data, encoding: .utf8) } ?? ""
        var textCopy = LocalSite.visibleText(ofHTML: indexHTML)
        // An animation's text copy opens with its description and closes with
        // its sources (`animationTextCopy`); a change to one of its files
        // through this path (replace_site_text, edit_site_file) renews only
        // the page's own text in between.
        if let existing, existing.isAnimation {
            let storedCopy = try await notebookFileStorage.artifactMarkdown(existing.id).markdown
            let storedIndex = try await notebookFileStorage.readLocalSiteFile(artifactID: existing.id, path: LocalSite.entryFile)
            let storedPageText = storedIndex.flatMap { String(data: $0, encoding: .utf8) }.map(LocalSite.visibleText(ofHTML:)) ?? ""
            textCopy = Self.animationTextCopy(storedCopy, replacingPageText: storedPageText, with: textCopy)
        }
        let artifact: ArtifactRecord
        do {
            artifact = try await notebookFileStorage.saveLocalSite(
                artifactID: existing?.id,
                title: siteTitle,
                files: siteFiles,
                textCopy: textCopy,
                homeNotebookID: filing.homeNotebookID,
                linkedNotebookIDs: filing.linkedNotebookIDs
            )
        } catch let error as ArtifactError {
            throw MCPError.invalidInput(error.localizedDescription)
        }
        // The folder is remembered on this Mac, so Update from Folder reads
        // it again without asking (the product owner, 2026-12-09: a site
        // worked on locally kept showing the copy from when it was added).
        if let sourceFolder {
            Preferences.set(sourceFolder.standardizedFileURL.path, for: Prefs.Families.siteFolder.key(artifact.id))
        }
        let teamCopyIDs = try await refreshTeamCopies(ofPage: artifact.id, previouslyIn: existing?.teamID, filing: filing)
        return SiteSave(
            artifact: artifact,
            created: existing == nil,
            files: siteFiles,
            kept: kept,
            removed: removed,
            skipped: skipped,
            repositorySource: repositorySource,
            sourceCards: sourceCards,
            teamCopyIDs: teamCopyIDs
        )
    }

    // MARK: read_site_file

    /// One file of a site in the library, or — with no path — the list of its
    /// files, so a chat about to change a site can see what it has without
    /// reading each file back.
    func readSiteFile(
        site: String,
        path rawPath: String?,
        byteOffset: Int? = nil
    ) async throws -> String {
        let artifact = try await librarySite(site)
        let stored = (try await notebookFileStorage.localSiteFilePaths(artifactID: artifact.id) ?? []).filter { !SiteSourceCards.isGenerated($0) }
        let saveTool = artifact.isAnimation ? "save_animation" : artifact.kind == .slide ? "save_slides" : "save_site"
        let handleKey = artifact.isAnimation ? "animation" : artifact.kind == .slide ? "slide" : "site"
        guard let rawPath = Self.trimmedOrNil(rawPath) else {
            guard byteOffset == nil else { throw MCPError.invalidInput("byte_offset requires a file path.") }
            return try jsonString([
                "site": artifact.id,
                "url": artifact.linkedURL ?? "",
                "title": artifact.title,
                "files": stored.count,
                "file_paths": stored,
                "message": "‘\(artifact.title)’ has \(stored.count) file\(stored.count == 1 ? "" : "s") in the library. Pass path to read one. To change it, call \(saveTool) with \(handleKey) \"\(artifact.id)\" and only the files that change; the rest are kept.",
            ] as [String: Any])
        }
        guard let path = LocalSite.normalizePath(rawPath) else {
            throw MCPError.invalidInput("path must be a file path inside the site, such as index.html or css/site.css.")
        }
        guard let data = try await notebookFileStorage.readLocalSiteFile(artifactID: artifact.id, path: path) else {
            throw MCPError.invalidInput("‘\(artifact.title)’ has no file \(path). Its files: \(Self.pathList(stored)).")
        }
        var payload: [String: Any] = [
            "site": artifact.id,
            "path": path,
            "content_type": UTType(filenameExtension: (path as NSString).pathExtension)?.preferredMIMEType ?? "application/octet-stream",
            "bytes": data.count,
        ]
        if let byteOffset {
            // The pinned player can join complete Base64 quanta without decoding
            // a whole movie at once. Ordinary reads keep their existing limits.
            guard byteOffset >= 0, byteOffset < data.count else {
                throw MCPError.invalidInput("byte_offset must name a byte in this file.")
            }
            let chunkSize = 384 * 1024
            let end = byteOffset + min(chunkSize, data.count - byteOffset)
            payload["content_base64"] = data[byteOffset..<end].base64EncodedString()
            payload["byte_offset"] = byteOffset
            if end < data.count { payload["next_byte_offset"] = end }
        } else if !SiteFile.looksBinary(data), let text = String(data: data, encoding: .utf8) {
            payload["content"] = text
            if path == ConceptStory.fileName || SlideCheck.holdsSlide(path: path, text: text) {
                payload["slide_rule"] = Prompts.oneSlideRule
            }
        } else if data.count > LocalSite.maxInlineFileBytes {
            payload["note"] = "A binary file of \(data.count / 1_000_000) MB; not returned. A file under \(SiteSourceCards.folder)/ is ForeverLM's own, regenerated on every save."
        } else {
            payload["content_base64"] = data.base64EncodedString()
            payload["note"] = "A binary file; it is kept as it is when \(saveTool) is called without it."
        }
        return try jsonString(payload)
    }

    // MARK: replace_site_text

    /// One passage of a site changed in place: the app's **Change** action on
    /// a selection in an open Site, and the tool behind it. The passage is
    /// found in the page's source by `SiteTextEdit` — exactly once, or the
    /// call is refused with why — and the page is saved through the same path
    /// `save_site` takes, so every other file and the team copies are kept.
    /// `path` is the file inside the site, or the page's library address (the
    /// web view's current URL), or nothing for the entry page.
    func replaceSiteText(
        site: String,
        find: String,
        replace: String,
        path rawPath: String?
    ) async throws -> String {
        guard !SiteTextEdit.lines(of: find).isEmpty else {
            throw MCPError.invalidInput(SiteTextEdit.Failure.emptySelection.localizedDescription)
        }
        let artifact = try await librarySite(site)
        let path = try await storedSitePath(rawPath, of: artifact)
        guard let data = try await notebookFileStorage.readLocalSiteFile(artifactID: artifact.id, path: path),
              !SiteFile.looksBinary(data), let html = String(data: data, encoding: .utf8) else {
            throw MCPError.invalidInput("\(path) is not a text file of the site; only a page's text can be changed this way.")
        }
        let change: SiteTextEdit.Change
        do {
            change = try SiteTextEdit.apply(find: find, replace: replace, toHTML: html)
        } catch let failure as SiteTextEdit.Failure {
            throw MCPError.invalidInput(failure.localizedDescription)
        }
        let saved = try await saveSiteFiles(
            site: artifact.id, title: nil, html: nil,
            files: [["path": path, "content": change.html]],
            repository: nil, repositoryPath: nil, ref: nil,
            removeFiles: [], replaceAll: false,
            homeNotebookID: nil, notebookIDs: [],
            readRepository: nil,
            allowAnimation: true
        )
        let before = change.found.replacingOccurrences(of: "\n", with: " / ")
        let after = change.replacement.isEmpty ? "(removed)" : change.replacement.replacingOccurrences(of: "\n", with: " / ")
        let message = "Changed one passage of \(path) on ‘\(artifact.title)’: “\(before)” is now “\(after)”. Every other file is as it was."
        let base = saved.artifact.linkedURL.flatMap(URL.init(string:)) ?? LinkedPage.localSiteURL(artifactID: saved.artifact.id)
        let pageURL = path == LocalSite.entryFile ? base : base.appendingPathComponent(path)
        let links = await canvasLinks(for: saved)
        var payload: [String: Any] = [
            "status": "changed",
            "site": saved.artifact.id,
            "url": pageURL.absoluteString,
            "path": path,
            "found": change.found,
            "replacement": change.replacement,
            "diff": "- \(before)\n+ \(after)",
            "message": message + links.sentence + SlideCheck.sentence(for: saved),
        ]
        payload.merge(links.fields) { _, new in new }
        payload.merge(SlideCheck.fields(for: saved)) { _, new in new }
        return try jsonString(payload)
    }

    /// The stored file a `path` argument names: a path inside the site, the
    /// page's library address (the web view's current URL), or nothing for
    /// the entry page.
    func storedSitePath(_ rawPath: String?, of artifact: ArtifactRecord) async throws -> String {
        guard let rawPath = Self.trimmedOrNil(rawPath) else { return LocalSite.entryFile }
        let stored = (try await notebookFileStorage.localSiteFilePaths(artifactID: artifact.id) ?? []).filter { !SiteSourceCards.isGenerated($0) }
        if let url = URL(string: rawPath), url.scheme?.lowercased() == LinkedPage.localSiteScheme {
            guard let resolved = Self.storedSitePath(forPage: url, filePaths: stored) else {
                throw MCPError.invalidInput("\(rawPath) is not a page of ‘\(artifact.title)’. Its files: \(Self.pathList(stored)).")
            }
            return resolved
        }
        guard let normalized = LocalSite.normalizePath(rawPath) else {
            throw MCPError.invalidInput("path must be a file path inside the site, such as index.html or about.html, or the page's address.")
        }
        guard let match = stored.first(where: { $0.caseInsensitiveCompare(normalized) == .orderedSame }) else {
            throw MCPError.invalidInput("The site has no file \(normalized). Its files: \(Self.pathList(stored)).")
        }
        return match
    }

    // MARK: edit_site_file

    /// How many edits one call may carry.
    static let maxSiteFileEdits = 20

    /// One part of a site's or concept card's file changed in place: a piece
    /// of the file's own text, or the element with an id, replaced, and every
    /// other character kept (`SiteSourceEdit`). The edit a learner asks for
    /// out loud ("make this arrow thicker"), small enough that the answer
    /// comes back while they are still looking at the card. The file is saved
    /// through the path `save_site` takes; the files it replaces are kept as
    /// a version (`restore_site_version`), and a page showing the site draws
    /// the change without being reloaded by hand.
    func editSiteFile(
        site: String,
        path rawPath: String?,
        edits rawEdits: [Any]?,
        changeNote: String? = nil
    ) async throws -> String {
        let artifact = try await librarySite(site)
        let path = try await storedSitePath(rawPath, of: artifact)
        let edits = try Self.siteFileEdits(rawEdits)
        guard let data = try await notebookFileStorage.readLocalSiteFile(artifactID: artifact.id, path: path),
              !SiteFile.looksBinary(data), let text = String(data: data, encoding: .utf8) else {
            throw MCPError.invalidInput("\(path) is not a text file of ‘\(artifact.title)’; only a text file (HTML, SVG, CSS, JavaScript, JSON) can be changed this way.")
        }
        let applied: SiteSourceEdit.Applied
        do {
            applied = try SiteSourceEdit.apply(edits, to: text)
        } catch let failure as SiteSourceEdit.Failure {
            throw MCPError.invalidInput("Nothing was changed in \(path). \(failure.localizedDescription)")
        }
        // A story is checked whole whichever way it is changed, and its page follows it.
        var files: [[String: Any]] = [["path": path, "content": applied.text]]
        if path == ConceptStory.fileName {
            var stored = try await notebookFileStorage.localSiteFiles(artifactID: artifact.id) ?? []
            stored.removeAll { $0.path == path }
            stored.append(SiteFile(path: path, data: Data(applied.text.utf8)))
            let before = stored.first { $0.path == LocalSite.entryFile }?.data
            _ = try Self.settleStory(in: &stored)
            if let page = stored.first(where: { $0.path == LocalSite.entryFile })?.data, page != before {
                files.append(["path": LocalSite.entryFile, "content": String(decoding: page, as: UTF8.self)])
            }
        }
        let known = Set(try await notebookFileStorage.siteVersions(artifactID: artifact.id).map(\.id))
        let saved = try await saveSiteFiles(
            site: artifact.id, title: nil, html: nil,
            files: files,
            repository: nil, repositoryPath: nil, ref: nil,
            removeFiles: [], replaceAll: false,
            homeNotebookID: nil, notebookIDs: [],
            readRepository: nil,
            allowAnimation: true
        )
        let kept = try await notebookFileStorage.siteVersions(artifactID: artifact.id).first { !known.contains($0.id) }
        // A change the learner asked for is feedback on the explainer: the
        // next daily ones start with it (`ExplainerFeedback`).
        if artifact.isAnimation, Self.trimmedOrNil(changeNote) != nil {
            await recordExplainerChange(changeNote, on: saved.artifact)
        }
        let handleKey = artifact.isAnimation ? "animation_id" : artifact.kind == .slide ? "slide_id" : "site_id"
        let base = saved.artifact.linkedURL.flatMap(URL.init(string:)) ?? LinkedPage.localSiteURL(artifactID: saved.artifact.id)
        let pageURL = path == LocalSite.entryFile ? base : base.appendingPathComponent(path)
        var message = "Changed \(applied.changes.count) part\(applied.changes.count == 1 ? "" : "s") of \(path) on ‘\(saved.artifact.title)’; every other character of the file, and every other file, is as it was. Where the learner has it open, it has redrawn in place."
        message += kept == nil
            ? " No earlier version could be kept on this Mac."
            : " The files as they stood are kept: restore_site_version with site \"\(saved.artifact.id)\" undoes this."
        let links = await canvasLinks(for: saved)
        var payload: [String: Any] = [
            "status": "changed",
            "site": saved.artifact.id,
            handleKey: saved.artifact.id,
            "url": pageURL.absoluteString,
            "path": path,
            "bytes": applied.text.utf8.count,
            "changes": applied.changes.map { change -> [String: Any] in
                var row: [String: Any] = [
                    "before_characters": change.before.count,
                    "after_characters": change.after.count,
                ]
                switch change.target {
                case .text: row["find"] = SiteSourceEdit.Failure.sample(change.before)
                case .element(let id): row["element_id"] = id
                }
                return row
            },
            "replaced_version_id": kept.map { $0.id as Any } ?? NSNull(),
            "message": message + links.sentence + SlideCheck.sentence(for: saved),
        ]
        payload.merge(links.fields) { _, new in new }
        payload.merge(SlideCheck.fields(for: saved)) { _, new in new }
        if !saved.sourceCards.unresolved.isEmpty { payload["unresolved_page_links"] = saved.sourceCards.unresolved }
        return try jsonString(payload)
    }

    /// The `edits` argument as edits: each names its place by `find` or by
    /// `element_id`, never both, and carries the text that takes its place.
    static func siteFileEdits(_ raw: [Any]?) throws -> [SiteSourceEdit.Edit] {
        guard let raw, !raw.isEmpty else {
            throw MCPError.invalidInput("edits is required: one or more changes, each {\"find\": text of the file, \"replace\": new text} or {\"element_id\": an element's id, \"replace\": the whole new element}.")
        }
        guard raw.count <= maxSiteFileEdits else {
            throw MCPError.invalidInput("At most \(maxSiteFileEdits) edits in one call; for a larger change pass the whole file to save_site or save_animation.")
        }
        return try raw.enumerated().map { index, entry in
            guard let object = entry as? [String: Any] else {
                throw MCPError.invalidInput("edits[\(index)] must be an object with find or element_id, and replace.")
            }
            let find = object["find"] as? String ?? ""
            let elementID = (object["element_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard let replace = object["replace"] as? String else {
                throw MCPError.invalidInput("edits[\(index)] has no replace: the text that takes the place of what it names (an empty string removes it).")
            }
            switch (find.isEmpty, elementID.isEmpty) {
            case (false, true): return SiteSourceEdit.Edit(target: .text(find), replacement: replace)
            case (true, false): return SiteSourceEdit.Edit(target: .element(id: elementID), replacement: replace)
            case (false, false):
                throw MCPError.invalidInput("edits[\(index)] names its place twice: pass find or element_id, not both.")
            case (true, true):
                throw MCPError.invalidInput("edits[\(index)] names no place: pass find (text of the file) or element_id (an element's id).")
            }
        }
    }

    // MARK: list_site_versions, restore_site_version

    /// The site's or concept card's versions on this Mac, newest first: its
    /// files as they stood just before each change.
    func listSiteVersions(site: String) async throws -> String {
        let artifact = try await librarySite(site)
        let versions = try await notebookFileStorage.siteVersions(artifactID: artifact.id)
        let byteCounts = try await notebookFileStorage.siteVersionByteCounts(artifactID: artifact.id, versions: versions)
        return try jsonString([
            "site": artifact.id,
            "title": artifact.title,
            "url": artifact.linkedURL ?? "",
            "updated_at": KnowledgeStore.iso8601Formatter.string(from: artifact.updatedAt),
            "version_count": versions.count,
            "versions": versions.map { Self.siteVersionRow($0, bytes: byteCounts[$0.id]) },
            "guidance": versions.isEmpty
                ? "This Mac keeps no earlier version of ‘\(artifact.title)’ yet. One is kept each time a save changes its files (save_site, save_animation, edit_site_file, replace_site_text, a restore), on the Mac that made the change; another Mac keeps its own."
                : "Each version is the files as they stood just before a change replaced them, kept on this Mac only, at most \(SiteVersionPolicy.maximumVersionsPerSite). restore_site_version makes one the site again (the newest when no version_id is passed, which undoes the last change) and keeps the files it replaces as a version first, so a restore is undone the same way.",
        ] as [String: Any])
    }

    /// A version's files become the site's again. With no `version_id` the
    /// newest version is restored: the last change undone. The files the
    /// restore replaces are kept as a version of their own, whose id the
    /// answer names, so calling it again puts the change back.
    func restoreSiteVersion(site: String, versionID rawVersionID: String?) async throws -> String {
        let artifact = try await librarySite(site)
        let before = try await notebookFileStorage.siteVersions(artifactID: artifact.id)
        guard !before.isEmpty else {
            throw MCPError.invalidInput("Nothing was restored. This Mac keeps no earlier version of ‘\(artifact.title)’: a version is kept when a save changes its files, on the Mac that made the change.")
        }
        let version: SiteVersion
        if let versionID = Self.trimmedOrNil(rawVersionID) {
            guard let named = before.first(where: { $0.id == versionID }) else {
                throw MCPError.notFound("Version not found: \(versionID). Use list_site_versions to see the versions of ‘\(artifact.title)’ this Mac keeps.")
            }
            version = named
        } else {
            version = before[0]
        }
        let restored: ArtifactRecord
        do {
            restored = try await notebookFileStorage.restoreSiteVersion(artifactID: artifact.id, version: version)
        } catch let error as ArtifactError {
            throw MCPError.invalidInput(error.localizedDescription)
        }
        let filing = try await pageFiling(existing: artifact, homeNotebookID: nil, notebookIDs: [])
        let teamCopyIDs = try await refreshTeamCopies(ofPage: restored.id, previouslyIn: artifact.teamID, filing: filing)
        let known = Set(before.map(\.id))
        let kept = try await notebookFileStorage.siteVersions(artifactID: artifact.id).first { !known.contains($0.id) }
        let when = KnowledgeStore.iso8601Formatter.string(from: version.savedAt)
        var payload: [String: Any] = [
            "status": "restored",
            "site": restored.id,
            "title": restored.title,
            "url": restored.linkedURL ?? "",
            "restored_version": Self.siteVersionRow(version, bytes: nil),
            "replaced_version_id": kept.map { $0.id as Any } ?? NSNull(),
            "message": kept == nil
                ? "‘\(restored.title)’ already held the files of the version from \(when), so nothing changed."
                : "Restored ‘\(restored.title)’ to its files from \(when). Where the learner has it open, it has redrawn in place. The files it replaced are kept as replaced_version_id; restore_site_version with that id puts them back.",
        ]
        if !teamCopyIDs.isEmpty { payload["team_copies"] = teamCopyIDs }
        return try jsonString(payload)
    }

    private static func siteVersionRow(_ version: SiteVersion, bytes: Int?) -> [String: Any] {
        var row: [String: Any] = [
            "version_id": version.id,
            "saved_at": KnowledgeStore.iso8601Formatter.string(from: version.savedAt),
            "reason": version.reason.rawValue,
            "summary": version.reason.summary,
        ]
        if let bytes { row["bytes"] = bytes }
        return row
    }

    // MARK: get_app_context: the site or concept card the learner has open

    /// How much of a pointed part's source one answer carries.
    static let maxPointedSourceCharacters = 6_000

    /// `get_app_context`, with the sites and concept cards open in Browser
    /// tabs after the windows: the page the learner touched last, where it
    /// stands, the part their pointer rests on and that part's source from
    /// the stored file, ready for `edit_site_file`. The learner says "change
    /// this piece" out loud; this is how the assistant hearing it knows the
    /// piece (product owner, 2026-12-19). The page marks the part for a
    /// moment as it is read, so the learner sees what "this" was taken to be.
    func getAppContextWithOpenPages(
        windows: [MCPAppWindows.Window] = MCPAppWindows.current,
        pages: [MCPOpenSitePages.Page] = MCPOpenSitePages.current,
        now: Date = Date()
    ) async throws -> String {
        let base = try getAppContext(windows: windows)
        guard let open = try await openSitePagesContext(pages, now: now) else { return base }
        return base + "\n\n" + open
    }

    func openSitePagesContext(_ pages: [MCPOpenSitePages.Page], now: Date = Date()) async throws -> String? {
        var described: [(page: MCPOpenSitePages.Page, artifact: ArtifactRecord)] = []
        for page in pages {
            // A page whose site has since left the library is not open work.
            guard let artifact = try await existingSiteArtifact(handle: page.siteID) else { continue }
            described.append((page, artifact))
        }
        guard let front = described.first else { return nil }
        func name(_ artifact: ArtifactRecord) -> String {
            artifact.isAnimation
                ? "Animated slide ‘\(artifact.title)’ (animation_id: \(artifact.id))"
                : artifact.kind == .slide ? "Slide ‘\(artifact.title)’ (slide_id: \(artifact.id))"
                : "Site ‘\(artifact.title)’ (site_id: \(artifact.id))"
        }
        var lines = [
            described.count == 1
                ? "Open in ForeverLM:"
                : "Open in ForeverLM, the page the learner touched last first:",
            "- \(name(front.artifact)), at \(front.page.address)",
        ]
        if !front.page.place.isEmpty { lines.append("  Where the page stands: \(front.page.place)") }
        if !front.page.selectedText.isEmpty { lines.append("  Words the learner has selected: “\(front.page.selectedText)”") }
        var markedID: String?
        if let pointed = front.page.pointed {
            let part = try await pointedPartContext(pointed, page: front.page, artifact: front.artifact, now: now)
            lines.append(contentsOf: part.lines)
            markedID = part.elementID
            NotificationCenter.default.post(
                name: .openSitePartWasRead,
                object: nil,
                userInfo: ["tabID": front.page.tabID].merging(markedID.map { ["elementID": $0] } ?? [:]) { first, _ in first }
            )
        } else {
            lines.append("  The pointer has not rested on a part of it yet. Ask the learner to point at the piece they mean, or read the file with read_site_file.")
        }
        for other in described.dropFirst() {
            lines.append("- \(name(other.artifact)), at \(other.page.address)\(other.page.place.isEmpty ? "" : " (\(other.page.place))")")
        }
        let handle = front.artifact.id
        lines.append("")
        lines.append("To change a part of it, call edit_site_file with site \"\(handle)\" and edits naming the part by element_id (or by find, a piece of the file's text): only that part is replaced, the page redraws in place where the learner left it with the change marked, and restore_site_version with site \"\(handle)\" undoes it. When the learner says \"this\", they mean the part the pointer rests on, or the words they selected. Say back in a few words what you changed.")
        return lines.joined(separator: "\n")
    }

    /// The lines that describe the part under the pointer, and the id of the
    /// element whose source they carry.
    private func pointedPartContext(
        _ pointed: MCPOpenSitePages.PointedPart,
        page: MCPOpenSitePages.Page,
        artifact: ArtifactRecord,
        now: Date
    ) async throws -> (lines: [String], elementID: String?) {
        let seconds = max(0, Int(now.timeIntervalSince(pointed.at)))
        let age = seconds < 90 ? "\(seconds) s ago" : "\(seconds / 60) min ago"
        var what = pointed.element
        if !pointed.label.isEmpty { what += " ‘\(pointed.label)’" }
        if !pointed.text.isEmpty { what += " reading “\(pointed.text)”" }
        var lines = ["  The pointer \(pointed.clicked ? "last clicked" : "rests") on (\(age)): \(what)"]
        if seconds >= 180 {
            lines.append("  That was a while ago: check with the learner that it is still the part they mean.")
        }
        if !pointed.heading.isEmpty { lines.append("  Under the heading “\(pointed.heading)”") }
        if !pointed.recallQuestion.isEmpty { lines.append("  In the card's quiz this part answers: “\(pointed.recallQuestion)”") }

        // The page's file, and the source of the named parts around the
        // pointer in it, innermost first.
        let stored = (try await notebookFileStorage.localSiteFilePaths(artifactID: artifact.id) ?? []).filter { !SiteSourceCards.isGenerated($0) }
        var path = LocalSite.entryFile
        if let address = URLComponents(string: page.address),
           let library = LocalSiteWebAddress.libraryURL(forPath: address.percentEncodedPath, query: ""),
           let resolved = Self.storedSitePath(forPage: library, filePaths: stored) {
            path = resolved
        }
        var html: String?
        if let data = try await notebookFileStorage.readLocalSiteFile(artifactID: artifact.id, path: path), !SiteFile.looksBinary(data) {
            html = String(data: data, encoding: .utf8)
        }
        var sources: [(part: MCPOpenSitePages.NamedPart, source: String)] = []
        if let html {
            for part in pointed.named {
                if let source = SiteSourceEdit.elementSource(id: part.id, in: html) { sources.append((part, source)) }
            }
        }
        guard let nearest = sources.first else {
            if !pointed.named.isEmpty {
                lines.append("  Parts with an id around it on the page, innermost first: \(pointed.named.map { "#\($0.id) <\($0.tag)>" }.joined(separator: ", ")). None of them is in \(path) as written (a script makes them), so read the file with read_site_file and change it with edit_site_file's find.")
            } else {
                lines.append("  No element with an id encloses it. Read \(path) with read_site_file and change it with edit_site_file's find, a piece of the file's own text.")
            }
            if !pointed.renderedHTML.isEmpty {
                lines.append("  Its markup as the page holds it now, scripts run (the file's text can differ):")
                lines.append("  ```html\n\(pointed.renderedHTML)\n  ```")
            }
            return (lines, nil)
        }
        lines.append("  Parts of \(path) around it that edit_site_file can replace by element_id, innermost first: " + sources.map { entry in
            var text = "\"\(entry.part.id)\" <\(entry.part.tag)>"
            if !entry.part.label.isEmpty { text += " ‘\(entry.part.label)’" }
            return text + " (\(entry.source.count) characters)"
        }.joined(separator: "; "))
        let limit = Self.maxPointedSourceCharacters
        if nearest.source.count <= limit {
            lines.append("  The source of \"\(nearest.part.id)\" in \(path), whole:")
            lines.append("  ```html\n\(nearest.source)\n  ```")
        } else {
            lines.append("  The source of \"\(nearest.part.id)\" in \(path), its first \(limit) of \(nearest.source.count) characters (read the rest with read_site_file, and change a piece of it with edit_site_file's find):")
            lines.append("  ```html\n\(nearest.source.prefix(limit))\n  ```")
        }
        if pointed.named.first?.id != nearest.part.id, !pointed.renderedHTML.isEmpty, pointed.renderedHTML.count < nearest.source.count {
            lines.append("  Inside it, the element under the pointer as the page holds it now: \(String(pointed.renderedHTML.prefix(400)))")
        }
        return (lines, nearest.part.id)
    }

    // MARK: Resolving a site
    /// The Sites or Animations entry a handle names — by record id or by its
    /// library address — when this library has one.
    ///
    /// The learner's own entry is the site's anchor: a team's copy is found
    /// by its id too, but answered with the entry in My Library when there is
    /// one, so a change is made once and flows to the copies.
    func existingSiteArtifact(handle: String?) async throws -> ArtifactRecord? {
        guard let handle = handle.flatMap(Self.siteHandle)?.lowercased() else { return nil }
        let artifacts = try await notebookFileStorage.loadArtifacts(notebookID: nil)
            .filter { $0.linkedKind == .foreverlmSite }
        guard let match = artifacts.first(where: { $0.id.lowercased() == handle }) else {
            // A slide's files are read and changed as a site's are.
            return try await notebookFileStorage.loadSlides().first { $0.id.lowercased() == handle }?.record
        }
        guard let teamID = match.teamID else { return match }
        return artifacts.first(where: { original in
            original.teamID == nil
                && (original.linkedURL == match.linkedURL
                    || TeamContentIdentity.artifactCopyID(teamID: teamID, original: original) == match.id)
        }) ?? match
    }

    /// The site a handle names, refused with why when there is none.
    func librarySite(_ handle: String) async throws -> ArtifactRecord {
        guard let text = Self.trimmedOrNil(handle) else {
            throw MCPError.invalidInput("site is required: the site's site_id from save_site or the Sites list, or its address.")
        }
        guard let found = try await existingSiteArtifact(handle: text) else {
            throw MCPError.invalidInput("No site, animation or slide of yours is named \(text).")
        }
        return found
    }


    /// The record id in a `foreverlm-site://` address, in the site's address
    /// on this Mac (`http://127.0.0.1:<port>/<id>/`, what a site's Copy Link
    /// copies), in its link (`https://foreverlm.com/open/site/<id>`, what a
    /// concept card's Copy Link copies and what a save returns as open_url)
    /// or the app's own `foreverlm://doc/<id>`; else the argument itself
    /// trimmed. Never nil for non-empty input. Shared with the animation
    /// tools, so a link pasted into a request names its card to every one.
    static func siteHandle(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // A slide or figure as the Canvas names it: figure:<site_id>/<page>#<element_id>.
        // A slide of its own is slide:<slide_id>.
        if let id = KnowledgeMap.ItemRef(text)?.pictureRecordID { return id }
        if let url = URL(string: text), let id = LinkedPage.localSiteID(from: url) { return id }
        if let url = URL(string: text), let id = LocalSiteWebAddress.siteID(from: url) { return id }
        if let url = URL(string: text), case .doc(let id)? = StudioEntityLink.parse(url) { return id }
        return text
    }

    /// After a save: the page's copies in every team that holds one, or that
    /// the save names through a team Notebook, refreshed from the learner's
    /// own entry — title, files, text copy and sources — and filed under the
    /// team Notebooks named (docs/teams-design.md, decision 17). Returns the
    /// ids of the teams whose copy was written, sorted. A team row saved
    /// itself (made before build 114) is its team's record, not a copy in
    /// it: the share only sends the change out, and that team is not listed.
    func refreshTeamCopies(
        ofPage artifactID: String,
        previouslyIn previousTeamID: String?,
        filing: StorageService.PublishedPageFiling
    ) async throws -> [String] {
        var teamIDs = Set(try await notebookFileStorage.teamsHoldingArtifact(artifactID).map(\.id))
        if let previousTeamID { teamIDs.insert(previousTeamID) }
        teamIDs.formUnion(filing.teamNotebookIDs.keys)
        var copied: [String] = []
        for teamID in teamIDs.sorted() {
            do {
                let copy = try await notebookFileStorage.shareArtifact(
                    artifactID,
                    withTeam: teamID,
                    linkedTeamNotebookIDs: filing.teamNotebookIDs[teamID] ?? []
                )
                if copy.id != artifactID { copied.append(teamID) }
            } catch let error as KnowledgeStoreError {
                throw MCPError.invalidInput(error.localizedDescription)
            }
        }
        return copied
    }

    /// Where a save files the record (docs/teams-design.md, decision 17): the
    /// learner's own entry takes the Notebooks of My Library, and a team named
    /// through one of its Notebooks gets a copy. The Notebooks passed count for
    /// a new record only.
    func pageFiling(existing: ArtifactRecord?, homeNotebookID: String?, notebookIDs: [String]) async throws -> StorageService.PublishedPageFiling {
        do {
            return try await notebookFileStorage.publishedPageFiling(
                homeNotebookID: existing == nil ? homeNotebookID : nil,
                linkedNotebookIDs: existing == nil ? notebookIDs : []
            )
        } catch let error as ArtifactError {
            throw MCPError.invalidInput(error.localizedDescription)
        }
    }

    /// The stored files an update keeps: every file the call neither passes
    /// nor names in `remove_files`, and never ForeverLM's generated ones.
    static func mergeStoredSiteFiles(
        into files: inout [SiteFile],
        stored: [SiteFile],
        removeFiles: [String]
    ) throws -> (kept: [String], removed: [String]) {
        let removeSet = Set(removeFiles.compactMap(LocalSite.normalizePath).map { $0.lowercased() })
        if let clash = files.first(where: { removeSet.contains($0.path.lowercased()) }) {
            throw MCPError.invalidInput("\(clash.path) is passed in files and named in remove_files; do one or the other.")
        }
        let passed = Set(files.map { $0.path.lowercased() })
        var kept: [String] = []
        var removed: [String] = []
        for file in stored {
            let key = file.path.lowercased()
            if passed.contains(key) || SiteSourceCards.isGenerated(file.path) { continue }
            if removeSet.contains(key) {
                removed.append(file.path)
                continue
            }
            files.append(file)
            kept.append(file.path)
        }
        return (kept, removed)
    }

    /// A site in the library travels inside its record's CloudKit asset, so
    /// it has that asset's room and no more.
    // MARK: A folder on this Mac

    /// What reading a folder on this Mac as a site gave: its files, and what
    /// was left out with why.
    struct FolderSiteRead: Equatable {
        var files: [SiteFile]
        var skipped: [String]
        /// True when the folder had no index.html at its root and a start page
        /// listing its pages was written (`folderStartPage`).
        var wroteStartPage = false
    }

    /// Every file under `folder`, by its path inside it, as a site's files —
    /// how a walkthrough built in Claude or Codex comes into the library
    /// whole (the product owner, 2026-12-08: "we need to have support for
    /// integrating these kind of walkthroughs"). Hidden files and folders
    /// (.git, .DS_Store) are left out silently; a file whose path a site
    /// cannot serve, or a link pointing out of the folder, is left out and
    /// named. A folder with no index.html at its root but pages below it (a
    /// collection: coral/index.html, models/index.html) gets a start page
    /// listing them; a folder with no page at all is refused.
    static func folderSiteFiles(at folder: URL) throws -> FolderSiteRead {
        var read = try filesInFolder(at: folder)
        if read.files.contains(where: { $0.path == LocalSite.entryFile }) { return read }
        let pages = read.files.filter { ($0.path as NSString).lastPathComponent == LocalSite.entryFile }
        guard !pages.isEmpty else {
            throw MCPError.invalidInput("folder \(folder.path) has no index.html, at its root or below it: a site needs a page to open on.")
        }
        read.files.insert(SiteFile(path: LocalSite.entryFile, data: Data(folderStartPage(title: folder.lastPathComponent, pages: pages).utf8)), at: 0)
        read.wroteStartPage = true
        return read
    }

    /// Every file under `folder` that a page could load, and what was left out.
    static func filesInFolder(at folder: URL) throws -> FolderSiteRead {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard let root = realFilePath(folder.path), fm.fileExists(atPath: root, isDirectory: &isDirectory) else {
            throw MCPError.invalidInput("folder \(folder.path) is not a folder on this Mac. A folder must be on the Mac that answers (get_mcp_status names it).")
        }
        guard isDirectory.boolValue else {
            throw MCPError.invalidInput("folder \(folder.path) is a file; pass the folder that holds the site's index.html.")
        }
        // Paths are walked relative to the folder and resolved with realpath
        // on both sides: URL's standardizing strips a leading /private from
        // one form and not the other, which would misplace every file.
        guard let walker = fm.enumerator(atPath: root) else {
            throw MCPError.invalidInput("folder \(folder.path) could not be read.")
        }
        let rootPrefix = root.hasSuffix("/") ? root : root + "/"
        var files: [SiteFile] = []
        var skipped: [String] = []
        var total = 0
        while let relative = walker.nextObject() as? String {
            if (relative as NSString).lastPathComponent.hasPrefix(".") {
                walker.skipDescendants()
                continue
            }
            if walker.fileAttributes?[.type] as? FileAttributeType == .typeDirectory { continue }
            guard let target = realFilePath(rootPrefix + relative), target.hasPrefix(rootPrefix) else {
                skipped.append("\(relative): a link to a file outside the folder")
                continue
            }
            guard (try? fm.attributesOfItem(atPath: target))?[.type] as? FileAttributeType == .typeRegular else { continue }
            guard let path = LocalSite.normalizePath(relative) else {
                skipped.append("\(relative): not a path a site can serve (letters, digits, dots, hyphens and underscores)")
                continue
            }
            guard files.count < LocalSite.maxFiles else {
                throw MCPError.invalidInput("folder \(folder.path) holds more than \(LocalSite.maxFiles) files, the most a site can have. Pass a folder holding only the site.")
            }
            let data: Data
            do {
                data = try Data(contentsOf: URL(fileURLWithPath: target))
            } catch {
                skipped.append("\(relative): could not be read (\(error.localizedDescription))")
                continue
            }
            total += data.count
            guard total <= LocalSite.maxBytes else {
                throw MCPError.invalidInput("folder \(folder.path) comes to more than \(LocalSite.maxBytes / 1_000_000) MB, the most a site kept in the library can be so it syncs through iCloud with the record.")
            }
            files.append(SiteFile(path: path, data: data))
        }
        files.sort { $0.path < $1.path }
        return FolderSiteRead(files: files, skipped: skipped)
    }

    /// The canonical path of a file or folder, every link followed; nil when
    /// nothing is there.
    static func realFilePath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The page a collection of walkthroughs opens on when its folder has no
    /// index.html of its own: one link per page, named by the page's own
    /// title. A fixed template; the titles are escaped as text.
    static func folderStartPage(title: String, pages: [SiteFile]) -> String {
        let items = pages.map { page -> String in
            let html = String(data: page.data, encoding: .utf8) ?? ""
            let pageTitle = folderPageTitle(ofHTML: html) ?? (page.path as NSString).deletingLastPathComponent
            return "    <li><a href=\"\(page.path)\">\(pageTitle.htmlEscaped)</a></li>"
        }.joined(separator: "\n")
        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(title.htmlEscaped)</title>
        <style>
          :root { color-scheme: light dark; }
          body { margin: 0; font: 16px/1.5 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; background: Canvas; color: CanvasText; }
          main { max-width: 640px; margin: 0 auto; padding: 40px 24px; }
          h1 { font-size: 24px; margin: 0 0 20px; }
          ul { list-style: none; padding: 0; margin: 0; }
          li a { display: block; padding: 12px 0; border-bottom: 1px solid color-mix(in srgb, CanvasText 12%, transparent); color: inherit; text-decoration: none; }
          li a:hover { text-decoration: underline; }
        </style>
        </head>
        <body>
        <main>
          <h1>\(title.htmlEscaped)</h1>
          <ul>
        \(items)
          </ul>
        </main>
        </body>
        </html>
        """
    }

    /// The text of a page's <title>, entities decoded; nil when it has none.
    static func folderPageTitle(ofHTML html: String) -> String? {
        guard let open = html.range(of: "<title>", options: .caseInsensitive),
              let close = html.range(of: "</title>", options: .caseInsensitive, range: open.upperBound..<html.endIndex) else { return nil }
        let text = LocalSite.decodeEntities(String(html[open.upperBound..<close.lowerBound]))
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    static func checkLocalSiteSize(_ files: [SiteFile], noun: String) throws {
        guard files.count <= LocalSite.maxFiles else {
            throw MCPError.invalidInput("The \(noun) would have \(files.count) files; at most \(LocalSite.maxFiles). Drop some with remove_files.")
        }
        let total = files.reduce(0) { $0 + $1.data.count }
        guard total <= LocalSite.maxBytes else {
            throw MCPError.invalidInput("The \(noun)'s files come to \(total / 1_000_000) MB; one kept in the library can be at most \(LocalSite.maxBytes / 1_000_000) MB, so it syncs through iCloud with the record. Render videos smaller or shorter, or drop files with remove_files.")
        }
    }

    /// The file a library page address (`foreverlm-site://<id>/about.html`)
    /// names inside the site. A folder is its index.html.
    static func storedSitePath(forPage url: URL, filePaths: [String]) -> String? {
        var path = url.pathComponents.filter { $0 != "/" }.joined(separator: "/")
        if path.isEmpty || url.path.hasSuffix("/") {
            path = path.isEmpty ? LocalSite.entryFile : path + "/" + LocalSite.entryFile
        }
        guard let normalized = LocalSite.normalizePath(path) else { return nil }
        if let match = filePaths.first(where: { $0.caseInsensitiveCompare(normalized) == .orderedSame }) { return match }
        let asFolder = normalized + "/" + LocalSite.entryFile
        return filePaths.first(where: { $0.caseInsensitiveCompare(asFolder) == .orderedSame })
    }

    // MARK: Results

    func saveMessage(_ saved: SiteSave, noun: String, section: String, tool: String) -> String {
        let count = saved.files.count
        var message = "‘\(saved.artifact.title)’ is \(saved.created ? "saved" : "updated") in the library under \(section) with \(count) file\(count == 1 ? "" : "s"), and syncs through your iCloud like the rest of the library. It opens in ForeverLM, which never puts a \(noun) on the web. "
        if !saved.teamCopyIDs.isEmpty {
            message += "The team\(saved.teamCopyIDs.count == 1 ? "" : "s") holding it got the change in \(saved.teamCopyIDs.count == 1 ? "its" : "their") copy. "
        }
        if let source = saved.repositorySource {
            message += "Read from \(source.repository)\(source.ref.map { " at \($0)" } ?? "")\(source.path.map { ", folder \($0)" } ?? "")\(source.commit.map { " (commit \($0.prefix(12)))" } ?? ""). "
        }
        if !saved.kept.isEmpty {
            message += "\(saved.kept.count) stored file\(saved.kept.count == 1 ? " was" : "s were") kept unchanged: \(Self.pathList(saved.kept)). "
        }
        if !saved.removed.isEmpty {
            message += "Removed: \(saved.removed.joined(separator: ", ")). "
        }
        message += "Give the learner its two links: \(LocalSiteWebAddress.url(artifactID: saved.artifact.id).absoluteString) shows it in any browser on this Mac, Codex's or ChatGPT's in-app browser included, live from the library; \(Self.openURL(saved)) opens it in ForeverLM. "
        message += "To change it again, call \(tool) with \(noun == "animation" ? "animation" : "site") \"\(saved.artifact.id)\" and only the files that change; the rest are kept. To change one part of a file, call edit_site_file with the part's element id or the file's own text. read_site_file lists or reads its files."
        if !saved.sourceCards.cards.isEmpty {
            let sources = Set(saved.sourceCards.cards.values.map(\.sourceID)).count
            message += " \(sources) library source\(sources == 1 ? " is" : "s are") drawn as the app's banner card; the pictures and the card script live under \(SiteSourceCards.folder)/ and are regenerated on every save, so never draw your own."
        }
        if !saved.sourceCards.addresses.isEmpty {
            let addresses = saved.sourceCards.addresses.count
            message += " \(addresses) of the pages' web link\(addresses == 1 ? " points" : "s point") at a library source and \(addresses == 1 ? "is" : "are") drawn as that card too."
        }
        if !saved.sourceCards.unresolved.isEmpty {
            message += " No library source answers to \(saved.sourceCards.unresolved.joined(separator: ", ")); those links stay plain — check the ids with list_sources."
        }
        if !saved.skipped.isEmpty {
            message += " Skipped: \(saved.skipped.joined(separator: "; "))."
        }
        return message
    }

    /// The web address that opens the saved site (or animation) in the Mac
    /// app from any chat, Codex, Claude or ChatGPT: those make only web
    /// addresses clickable (`StudioEntityLink.webAddress`).
    static func openURL(_ saved: SiteSave) -> String {
        StudioEntityLink.webAddress(kind: saved.artifact.kind == .animation ? "doc" : "site", id: saved.artifact.id)
    }

    func savePayload(_ saved: SiteSave) -> [String: Any] {
        var payload: [String: Any] = [
            "status": saved.created ? "saved" : "updated",
            "site_id": saved.artifact.id,
            "url": saved.artifact.linkedURL ?? LinkedPage.localSiteURL(artifactID: saved.artifact.id).absoluteString,
            "open_url": Self.openURL(saved),
            "local_url": LocalSiteWebAddress.url(artifactID: saved.artifact.id).absoluteString,
            "title": saved.artifact.title,
            "files": saved.files.count,
            "file_paths": saved.files.map(\.path),
            "bytes": saved.files.reduce(0) { $0 + $1.data.count },
            "doc": artifactPayload(saved.artifact),
        ]
        if let source = saved.repositorySource { payload["source"] = source.payload }
        if !saved.teamCopyIDs.isEmpty { payload["team_ids_holding_copy"] = saved.teamCopyIDs }
        if !saved.kept.isEmpty { payload["kept_files"] = saved.kept }
        if !saved.removed.isEmpty { payload["removed_files"] = saved.removed }
        if !saved.skipped.isEmpty { payload["skipped"] = saved.skipped }
        payload.merge(SlideCheck.fields(for: saved)) { _, new in new }
        payload["source_cards"] = Set(saved.sourceCards.cards.values.map(\.sourceID)).count
        if !saved.sourceCards.addresses.isEmpty { payload["linked_addresses"] = saved.sourceCards.addresses }
        if !saved.sourceCards.unresolved.isEmpty { payload["unresolved_sources"] = saved.sourceCards.unresolved }
        return payload
    }

    static func trimmedOrNil(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Paths for a sentence: the first dozen, then how many more.
    static func pathList(_ paths: [String]) -> String {
        let shown = paths.prefix(12)
        let rest = paths.count - shown.count
        return shown.joined(separator: ", ") + (rest > 0 ? " and \(rest) more" : "")
    }

    // MARK: Inline files

    /// The files an argument carries: `html` as the entry page, and `files` as
    /// `{path, content}` or `{path, content_base64}` objects. Paths are
    /// checked here so a bad one is refused with its name before anything is
    /// saved; the library applies the same rule. `requireEntry` is false for an
    /// update that keeps the stored files, whose index.html may be one of them.
    static func inlineSiteFiles(html: String?, files rawFiles: [Any]?, requireEntry: Bool = true) throws -> [SiteFile] {
        var files: [SiteFile] = []
        var seen = Set<String>()
        if let html, !html.isEmpty {
            files.append(SiteFile(path: LocalSite.entryFile, data: Data(html.utf8)))
            seen.insert(LocalSite.entryFile)
        }
        for (index, entry) in (rawFiles ?? []).enumerated() {
            guard let object = entry as? [String: Any], let rawPath = object["path"] as? String else {
                throw MCPError.invalidInput("files[\(index)] must be an object with path and content (text) or content_base64 (bytes).")
            }
            guard let path = LocalSite.normalizePath(rawPath) else {
                throw MCPError.invalidInput("files[\(index)].path ‘\(rawPath)’ is not a file path a site can serve: relative, forward slashes, letters, digits, dots, hyphens and underscores, no dot segments.")
            }
            guard !seen.contains(path.lowercased()) else {
                throw MCPError.invalidInput(path == LocalSite.entryFile && html != nil
                    ? "Pass the entry page once: as html, or as a file named index.html."
                    : "The file \(path) appears twice.")
            }
            seen.insert(path.lowercased())
            let text = object["content"] as? String
            let base64 = object["content_base64"] as? String
            switch (text, base64) {
            case (let text?, nil):
                files.append(SiteFile(path: path, data: Data(text.utf8)))
            case (nil, let base64?):
                guard let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) else {
                    throw MCPError.invalidInput("\(path): content_base64 is not valid base64.")
                }
                files.append(SiteFile(path: path, data: data))
            default:
                throw MCPError.invalidInput("\(path): pass exactly one of content (text) or content_base64 (bytes).")
            }
        }
        guard files.count <= LocalSite.maxFiles else {
            throw MCPError.invalidInput("A site can have at most \(LocalSite.maxFiles) files.")
        }
        guard !requireEntry || seen.contains(LocalSite.entryFile) else {
            throw MCPError.invalidInput("A site needs an \(LocalSite.entryFile) at its root — pass it as html, or as a file named index.html.")
        }
        for file in files where file.data.count > LocalSite.maxInlineFileBytes {
            throw MCPError.invalidInput("\(file.path) is \(file.data.count / 1000) KB; a file can be at most \(LocalSite.maxInlineFileBytes / 1_000_000) MB.")
        }
        guard files.reduce(0, { $0 + $1.data.count }) <= LocalSite.maxInlineBytes else {
            throw MCPError.invalidInput("The files passed inline can be at most \(LocalSite.maxInlineBytes / 1_000_000) MB together; pass the rest in a second call, which keeps the stored files.")
        }
        return files
    }

    // MARK: Files from GitHub

    /// The text files under `path` in the repository at `ref`, read one by one
    /// through the gateway's read-only GitHub grant. The plugin returns text
    /// only — it refuses binaries and files over 1 MB — so images in the repo
    /// are skipped and named, and the site should reference pictures by an
    /// https URL or receive them inline as content_base64.
    private func readSiteFilesFromGitHub(repository rawRepository: String, path rawPath: String?, ref: String?) async throws -> SiteRepositoryRead {
        let repository = try Self.validatedGitHubRepository(rawRepository)
        let fullName = "\(repository.owner)/\(repository.repo)"
        var folder = rawPath?.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n\t")) ?? ""
        if folder == "." { folder = "" }
        var items: [URLQueryItem] = [URLQueryItem(name: "recursive", value: "true")]
        if !folder.isEmpty { items.append(URLQueryItem(name: "path", value: folder)) }
        if let ref { items.append(URLQueryItem(name: "ref", value: ref)) }
        let tree = try await Self.githubGatewayJSON(path: Self.githubRepoPath(repository, "/files"), query: items)
        let resolvedRef = (tree["ref"] as? String) ?? ref
        let entries = (tree["entries"] as? [[String: Any]]) ?? []
        if tree["truncated"] as? Bool == true {
            throw MCPError.invalidInput("\(fullName) has more files under \(folder.isEmpty ? "its root" : folder) than can be read in one save. Pass repository_path pointing at the folder that holds just the site.")
        }
        let blobs = entries.compactMap { entry -> String? in
            guard entry["type"] as? String == "file", let path = entry["path"] as? String else { return nil }
            return path
        }
        guard !blobs.isEmpty else {
            throw MCPError.invalidInput("No files found under \(folder.isEmpty ? "the root of" : "\(folder) in") \(fullName)\(resolvedRef.map { " at \($0)" } ?? "").")
        }
        guard blobs.count <= Self.maxRepositoryFiles else {
            throw MCPError.invalidInput("\(blobs.count) files under \(folder.isEmpty ? "the root of" : "\(folder) in") \(fullName); a site has at most \(Self.maxRepositoryFiles). Pass repository_path pointing at the folder that holds just the site.")
        }

        var files: [SiteFile] = []
        var skipped: [String] = []
        let prefix = folder.isEmpty ? "" : folder + "/"
        for blob in blobs {
            let relative = blob.hasPrefix(prefix) ? String(blob.dropFirst(prefix.count)) : blob
            guard let sitePath = LocalSite.normalizePath(relative) else {
                skipped.append("\(relative) (not a path a site can serve)")
                continue
            }
            var query = [URLQueryItem(name: "path", value: blob)]
            if let resolvedRef { query.append(URLQueryItem(name: "ref", value: resolvedRef)) }
            let file: [String: Any]
            do {
                file = try await Self.githubGatewayJSON(path: Self.githubRepoPath(repository, "/file"), query: query)
            } catch let error as MCPError {
                skipped.append("\(relative) (\(error.localizedDescription))")
                continue
            }
            guard let content = file["content"] as? String else {
                skipped.append("\(relative) (\((file["encoding_note"] as? String) ?? "no content returned"))")
                continue
            }
            if file["content_truncated"] as? Bool == true {
                skipped.append("\(relative) (longer than the plugin returns)")
                continue
            }
            files.append(SiteFile(path: sitePath, data: Data(content.utf8)))
        }
        let commit = (tree["sha"] as? String) ?? (tree["commit"] as? String)
        return SiteRepositoryRead(
            files: files,
            source: SiteRepositorySource(repository: fullName, ref: resolvedRef, path: folder.isEmpty ? nil : folder, commit: commit),
            skipped: skipped
        )
    }
}

// MARK: - Library sources on a site

/// The banner cards a site draws for its `foreverlm://source/<id>` links.
///
/// The product owner (2026-09-10), after a chat drew its own "document-style" thumbnails
/// for the studies on a crosswalk site: "these sites must have access to the
/// same banner style cards with a thumbnail that is stored somewhere". In the
/// app a Site's standalone source link already became the compact banner
/// (`LinkedDocWebView.sourceLinkScript`), resolved from the live library — but
/// anywhere else the same link was dead text, and a model that could not reach
/// the library's pictures drew its own. So on every save the Mac looks up every
/// source the pages link, renders the thumbnail the library rows draw
/// (`SourceArtwork`: a paper's first page, a chapter's cover, a stored icon),
/// and stores the pictures with the site's own files, beside the pages —
/// `foreverlm/thumbnails/<id>.jpg` — together with one script,
/// `foreverlm/source-cards.js`, that carries every card's title, metadata
/// and address and draws the card the way the app does. Each page that links
/// a source loads the script once. In a browser the card opens the source's
/// public page; in the app, whose host draws its own card from the live
/// library and opens Reader beside the site, the script steps aside. The
/// generated files are ForeverLM's: a copy passed back is dropped and the set
/// is made again, so a stale picture never outlives its source.
enum SiteSourceCards {
    static let folder = "foreverlm"
    static let scriptPath = "foreverlm/source-cards.js"
    static let thumbnailFolder = "foreverlm/thumbnails"
    /// Marks the script tag a page carries, so a page passed back is not given a second one.
    static let scriptMarker = "data-foreverlm-source-cards"
    /// Twice the largest frame the card draws the picture in, so it stays crisp on Retina.
    static let thumbnailMaxPixelSize: CGFloat = 144

    /// One source as the site's script knows it: what the app's card shows,
    /// plus where a browser opens it and where its picture is.
    struct Card: Codable, Equatable {
        var sourceID: String
        var title: String
        var subtitle: String
        var kind: String
        var glyph: String
        /// The source's public page, when it has one; nil leaves the card a label.
        var url: String?
        /// The library's picture, as a path inside the site.
        var thumbnail: String?
        /// A picture the library shows from the web (podcast art, a video still).
        var thumbnailURL: String?
    }

    /// What the library said about a link's token.
    struct Lookup {
        var card: Card
        /// The rendered picture, when the source has a file to render one from.
        var thumbnailJPEG: Data?
    }

    struct Attachment: Equatable {
        /// The cards by the token — or the web address — the pages link them with.
        var cards: [String: Card] = [:]
        /// Tokens no library source answers to, in the order the pages use them.
        /// A web address no source answers to is not listed: it is an ordinary
        /// link, and stays one.
        var unresolved: [String] = []
        /// The web addresses a library source answered to, in the order the
        /// pages use them.
        var addresses: [String] = []
    }

    static func isHTML(_ path: String) -> Bool {
        let lower = path.lowercased()
        return lower.hasSuffix(".html") || lower.hasSuffix(".htm")
    }

    /// A path ForeverLM writes: the card script and every thumbnail.
    static func isGenerated(_ path: String) -> Bool {
        let lower = path.lowercased()
        return lower == scriptPath || lower.hasPrefix(thumbnailFolder + "/")
    }

    private static let linkPattern = try! NSRegularExpression(
        pattern: #"foreverlm(?:-dev)?://source/([^\s"'<>?#)]+)"#,
        options: [.caseInsensitive]
    )

    /// The tokens of every source link in a page, in order, once each.
    static func tokens(inHTML html: String) -> [String] {
        tokens(of: linkPattern, in: html)
    }

    private static func tokens(of pattern: NSRegularExpression, in html: String) -> [String] {
        var tokens: [String] = []
        var seen = Set<String>()
        for match in pattern.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let range = Range(match.range(at: 1), in: html) else { continue }
            let raw = String(html[range])
            let token = (raw.removingPercentEncoding ?? raw).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty, seen.insert(token).inserted else { continue }
            tokens.append(token)
        }
        return tokens
    }

    private static let webFormPattern = try! NSRegularExpression(
        pattern: #"https://(?:www\.)?foreverlm\.com/open/source/([^/\s"'<>?#)&\\$`]+)"#,
        options: [.caseInsensitive]
    )

    /// The tokens of every source link written in its web form,
    /// `https://foreverlm.com/open/source/<id>`, in order, once each. A slide
    /// may keep its links in a script on the page, so they are read there too;
    /// an address a script puts together names no source by itself.
    static func webFormTokens(inHTML html: String) -> [String] {
        tokens(of: webFormPattern, in: html)
    }

    private static let webLinkPattern = try! NSRegularExpression(
        pattern: #"<a\b[^>]*?\bhref\s*=\s*(?:"([^"]*)"|'([^']*)')"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )

    /// Every web address a page links — `<a href="https://…">` — in order, once
    /// each, as the browser reads the attribute (`&amp;` is `&`). A relative
    /// address is one of the site's own pages and a `foreverlm://` link is a
    /// token (`tokens(inHTML:)`); neither is listed.
    static func webAddresses(inHTML html: String) -> [String] {
        var addresses: [String] = []
        var seen = Set<String>()
        for match in webLinkPattern.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            let range = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
            guard let swiftRange = Range(range, in: html) else { continue }
            let address = LocalSite.decodeEntities(String(html[swiftRange])).trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = address.lowercased()
            guard lower.hasPrefix("https://") || lower.hasPrefix("http://"), seen.insert(address).inserted else { continue }
            addresses.append(address)
        }
        return addresses
    }

    /// The page with the card script tag, added once: an earlier tag is
    /// replaced so a page passed back from `read_site_file` keeps one, and
    /// the address is relative to the page's own folder.
    static func injectingScript(into html: String, path: String) -> String {
        let depth = max(0, path.split(separator: "/").count - 1)
        let src = String(repeating: "../", count: depth) + scriptPath
        let tag = "<script defer src=\"\(src)\" \(scriptMarker)></script>"
        var page = html.replacingOccurrences(
            of: "(?is)[ \\t]*<script\\b[^>]*\\b\(scriptMarker)\\b[^>]*>\\s*</script>[ \\t]*\\r?\\n?",
            with: "",
            options: .regularExpression
        )
        if let range = page.range(of: "</head>", options: .caseInsensitive) {
            page.insert(contentsOf: tag + "\n", at: range.lowerBound)
        } else if let range = page.range(of: "</body>", options: [.caseInsensitive, .backwards]) {
            page.insert(contentsOf: tag + "\n", at: range.lowerBound)
        } else {
            page += "\n" + tag + "\n"
        }
        return page
    }

    /// Where a source's picture is stored in the site: its id as a file name
    /// the site can serve, made unique against the files already there.
    static func thumbnailPath(forSourceID id: String, taken: Set<String>) -> String {
        var stem = String(id.map { character -> Character in
            character.isASCII && (character.isLetter || character.isNumber || "._-".contains(character)) ? character : "-"
        })
        while let first = stem.first, !(first.isLetter || first.isNumber) { stem.removeFirst() }
        if stem.isEmpty { stem = "source" }
        if stem.count > 80 { stem = String(stem.prefix(80)) }
        var candidate = "\(thumbnailFolder)/\(stem).jpg"
        var suffix = 2
        while taken.contains(candidate.lowercased()) {
            candidate = "\(thumbnailFolder)/\(stem)-\(suffix).jpg"
            suffix += 1
        }
        return candidate
    }

    /// The library's picture for a source, as the JPEG the site stores — the
    /// same rendering the app's cards embed — or nil when the source has no
    /// file to draw one from.
    static func thumbnailJPEG(for article: StudioArticle) async -> Data? {
        guard let path = await Task.detached(priority: .utility, operation: {
            SourceArtwork.filePath(for: article)
        }).value else { return nil }
        guard let image = await SourceArtwork.thumbnail(for: .file(path), maxPixelSize: thumbnailMaxPixelSize),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: cgImage).representation(using: .jpeg, properties: [.compressionFactor: 0.82])
    }

    /// The card's second line: for a paper the Sources row's author · venue ·
    /// year without the "Unknown …" placeholders, else what the chat card says.
    static func subtitle(for article: StudioArticle, chat: ChatSourceCard) -> String {
        guard article.sourceType == .paper else { return chat.subtitle }
        let parts = article.paperMetadataDisplayParts.filter {
            $0 != StudioArticle.unknownPaperAuthor && $0 != StudioArticle.unknownPaperJournal && $0 != StudioArticle.unknownPaperYear
        }
        return parts.isEmpty ? chat.subtitle : parts.joined(separator: " · ")
    }

    /// Where a browser opens the source: the address the library records for
    /// sharing, else the same fallback exports use.
    static func publicURL(for article: StudioArticle) -> String? {
        if let stored = article.publicURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           stored.hasPrefix("https://") || stored.hasPrefix("http://") {
            return stored
        }
        return KnowledgeStore.defaultPublicURL(for: article)
    }

    /// Gives the site its cards. ForeverLM's earlier files are dropped, every
    /// page's source links — by id, and by web address — are looked up, each
    /// resolved source's picture is stored once, every page that links a
    /// resolved source loads the card script, and the script is written last
    /// with every card in it. A site without source links is returned
    /// untouched.
    static func attach(
        to files: inout [SiteFile],
        lookup: (String) async -> Lookup?,
        lookupAddresses: ([String]) async -> [String: Lookup] = { _ in [:] }
    ) async -> Attachment {
        files.removeAll { isGenerated($0.path) }
        var attachment = Attachment()
        var pages: [(index: Int, keys: [String])] = []
        var tokenOrder: [String] = []
        var addressOrder: [String] = []
        var seen = Set<String>()
        for (index, file) in files.enumerated() where isHTML(file.path) {
            guard let html = String(data: file.data, encoding: .utf8) else { continue }
            let found = tokens(inHTML: html)
            let addresses = webAddresses(inHTML: html)
            guard !found.isEmpty || !addresses.isEmpty else { continue }
            pages.append((index, found + addresses))
            for token in found where seen.insert(token).inserted { tokenOrder.append(token) }
            for address in addresses where seen.insert(address).inserted { addressOrder.append(address) }
        }
        guard !tokenOrder.isEmpty || !addressOrder.isEmpty else { return attachment }

        // A token names a source and is answered on its own; one no source
        // answers to is reported, since the author meant a source. The web
        // addresses are asked together, and one no source answers to is
        // simply a link. A card found by address opens what the author
        // linked — the address, not the library's public page for it.
        var resolved: [(key: String, lookup: Lookup)] = []
        for token in tokenOrder {
            if let found = await lookup(token) {
                resolved.append((token, found))
            } else {
                attachment.unresolved.append(token)
            }
        }
        let addressLookups = addressOrder.isEmpty ? [:] : await lookupAddresses(addressOrder)
        for address in addressOrder {
            guard var found = addressLookups[address] else { continue }
            found.card.url = address
            resolved.append((address, found))
            attachment.addresses.append(address)
        }
        guard !resolved.isEmpty else { return attachment }

        var thumbnails: [SiteFile] = []
        var thumbnailPaths: [String: String] = [:]
        var taken = Set(files.map { $0.path.lowercased() })
        for (key, item) in resolved {
            var found = item
            if let jpeg = found.thumbnailJPEG {
                if let stored = thumbnailPaths[found.card.sourceID] {
                    found.card.thumbnail = stored
                } else if files.count + thumbnails.count + 1 < LocalSite.maxFiles {
                    let path = thumbnailPath(forSourceID: found.card.sourceID, taken: taken)
                    taken.insert(path.lowercased())
                    thumbnails.append(SiteFile(path: path, data: jpeg))
                    thumbnailPaths[found.card.sourceID] = path
                    found.card.thumbnail = path
                }
                if found.card.thumbnail != nil { found.card.thumbnailURL = nil }
            }
            attachment.cards[key] = found.card
        }
        guard !attachment.cards.isEmpty else { return attachment }

        for page in pages where page.keys.contains(where: { attachment.cards[$0] != nil }) {
            let file = files[page.index]
            guard let html = String(data: file.data, encoding: .utf8) else { continue }
            files[page.index] = SiteFile(path: file.path, data: Data(injectingScript(into: html, path: file.path).utf8))
        }
        files.append(contentsOf: thumbnails)
        files.append(SiteFile(path: scriptPath, data: Data(script(cards: attachment.cards).utf8)))
        return attachment
    }

    /// The card script with its cards written in.
    static func script(cards: [String: Card]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let json = (try? encoder.encode(cards)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return scriptTemplate
            .replacingOccurrences(of: "__FOREVERLM_CARDS__", with: json)
            .replacingOccurrences(of: "__FOREVERLM_CARD_STYLE__", with: cardStyle)
    }

    /// How a card looks — the Sources row's shape: the picture at the row's
    /// portrait size, the title on up to two lines, the metadata line under
    /// it. Shared with the app's own card (`LinkedDocWebView.sourceLinkScript`)
    /// so a site's card is the same card wherever it is seen.
    static let cardStyle = """
      :host { display:block; min-width:0; color:inherit; }
      .card { align-items:center; background:rgba(120,120,128,.10); border:1px solid rgba(120,120,128,.20); border-radius:10px; box-sizing:border-box; color:inherit; display:flex; font-family:-apple-system,BlinkMacSystemFont,system-ui,sans-serif; gap:10px; min-height:58px; padding:6px 10px; text-align:left; transition:background-color .12s ease; width:100%; }
      .card:hover { background:rgba(120,120,128,.20); }
      .thumb { align-items:center; background:rgba(120,120,128,.16); border-radius:6px; box-sizing:border-box; display:flex; flex:0 0 36px; height:46px; justify-content:center; overflow:hidden; width:36px; }
      img { display:block; height:100%; object-fit:cover; width:100%; }
      .glyph { color:currentColor; font-size:13px; font-weight:650; opacity:.68; }
      .copy { display:flex; flex:1 1 auto; flex-direction:column; min-width:0; }
      .title { color:inherit; display:-webkit-box; font-size:13px; font-weight:600; line-height:1.25; overflow:hidden; -webkit-box-orient:vertical; -webkit-line-clamp:2; }
      .subtitle { color:inherit; font-size:11px; line-height:1.3; margin-top:2px; opacity:.62; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
      .arrow { color:inherit; flex:0 0 auto; font-size:20px; opacity:.42; }
    """

    /// The script a site serves. It mirrors the app's `sourceLinkScript`: the
    /// same notion of a source link — a `foreverlm://source/<id>` token, or a
    /// web address the library answered to at save — the same rule for
    /// which links become cards (a link standing alone in its element, or one
    /// marked `data-foreverlm-source-card`; a link by address never inside the
    /// page's nav, header or footer), the same card. Two things differ. The
    /// cards are the ones written in at save, so nothing is fetched — a
    /// sandboxed page cannot rely on storage or a session — and the pictures
    /// are the site's own files, found relative to the script. And the click
    /// goes to the source's public page in a new tab, because a browser has no
    /// Reader; in the app, whose
    /// message handler is present before this runs, the script does nothing
    /// and the app's own card takes over.
    static let scriptTemplate = #"""
    (function () {
      var CARDS = __FOREVERLM_CARDS__;
      try {
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.linkedPageSourceLinks) { return; }
      } catch (_) {}
      if (window.__foreverlmSiteSourceCards) { return; }
      window.__foreverlmSiteSourceCards = true;

      var scriptURL = (document.currentScript && document.currentScript.src) || '';
      var scheduled = false;

      function assetURL(path) {
        try { return new URL('../' + path, scriptURL).href; } catch (_) { return path; }
      }

      function sourceLink(anchor) {
        if (!anchor || !anchor.getAttribute) { return null; }
        var raw = anchor.getAttribute('href') || '';
        var url;
        try { url = new URL(raw, location.href); } catch (_) { return null; }
        var scheme = url.protocol.toLowerCase();
        if (scheme === 'http:' || scheme === 'https:') {
          // A source linked by its own web address: its card was written in
          // at save under the address as the page wrote it. Any other
          // address is an ordinary link and stays one.
          var address = raw.trim();
          if (CARDS[address]) { return { token: address, href: url.href, web: true }; }
          if (CARDS[url.href]) { return { token: url.href, href: url.href, web: true }; }
          return null;
        }
        if (scheme !== 'foreverlm:' && scheme !== 'foreverlm-dev:') { return null; }
        if (url.hostname.toLowerCase() !== 'source') { return null; }
        var token = url.pathname.replace(/^\/+/, '').split('/')[0] || '';
        try { token = decodeURIComponent(token); } catch (_) {}
        token = token.trim();
        return token ? { token: token, href: url.href, web: false } : null;
      }

      function shouldDecorate(anchor, web) {
        if (anchor.hasAttribute('data-foreverlm-source-card')) { return true; }
        if (web && anchor.closest && anchor.closest('nav, header, footer')) { return false; }
        var label = (anchor.textContent || '').trim().toLowerCase();
        if (/^open(?: this source)? in (?:the )?reader[.!]?$/.test(label)) { return true; }
        var parent = anchor.parentElement;
        if (!parent) { return false; }
        var remainder = (parent.textContent || '').replace(anchor.textContent || '', '').trim();
        return !remainder && parent.children.length === 1;
      }

      function fallbackGlyph(card) {
        var glyph = (card.glyph || 'S').trim();
        return glyph.length > 2 ? glyph.slice(0, 2) : glyph;
      }

      function decorate(anchor, card, web) {
        if (!card || !shouldDecorate(anchor, web)) { return; }
        if (anchor.dataset.foreverlmSourceCardID === card.sourceID) { return; }
        anchor.dataset.foreverlmSourceCardID = card.sourceID;
        var opens = card.url;
        if (opens) {
          anchor.setAttribute('href', opens);
          anchor.setAttribute('target', '_blank');
          anchor.setAttribute('rel', 'noopener');
          anchor.setAttribute('aria-label', 'Open ' + card.title);
        } else {
          anchor.removeAttribute('href');
          anchor.setAttribute('aria-label', card.title + ', in the ForeverLM library');
        }
        anchor.setAttribute('title', card.subtitle || card.title);
        anchor.style.setProperty('display', 'block', 'important');
        anchor.style.setProperty('width', '100%', 'important');
        anchor.style.setProperty('min-width', '0', 'important');
        anchor.style.setProperty('padding', '0', 'important');
        anchor.style.setProperty('border', '0', 'important');
        anchor.style.setProperty('background', 'transparent', 'important');
        anchor.style.setProperty('color', 'inherit', 'important');
        anchor.style.setProperty('text-decoration', 'none', 'important');
        anchor.style.setProperty('cursor', opens ? 'pointer' : 'default', 'important');

        var host = document.createElement('span');
        host.style.display = 'block';
        host.style.minWidth = '0';
        var root = host.attachShadow({ mode: 'open' });
        var style = document.createElement('style');
        style.textContent = `
    __FOREVERLM_CARD_STYLE__
        `;
        var body = document.createElement('span');
        body.className = 'card';
        var thumb = document.createElement('span');
        thumb.className = 'thumb';
        var picture = card.thumbnail ? assetURL(card.thumbnail) : (card.thumbnailURL || '');
        if (picture) {
          var image = document.createElement('img');
          image.alt = '';
          image.loading = 'lazy';
          image.src = picture;
          image.addEventListener('error', function () {
            thumb.replaceChildren();
            var glyph = document.createElement('span');
            glyph.className = 'glyph';
            glyph.textContent = fallbackGlyph(card);
            thumb.append(glyph);
          });
          thumb.append(image);
        } else {
          var glyph = document.createElement('span');
          glyph.className = 'glyph';
          glyph.textContent = fallbackGlyph(card);
          thumb.append(glyph);
        }
        var copy = document.createElement('span');
        copy.className = 'copy';
        var title = document.createElement('span');
        title.className = 'title';
        title.textContent = card.title || 'Source';
        var subtitle = document.createElement('span');
        subtitle.className = 'subtitle';
        subtitle.textContent = card.subtitle || 'ForeverLM source';
        copy.append(title, subtitle);
        var trail = document.createElement('span');
        trail.className = 'arrow';
        trail.setAttribute('aria-hidden', 'true');
        trail.textContent = card.url ? '\u2197' : '';
        body.append(thumb, copy, trail);
        root.append(style, body);
        anchor.replaceChildren(host);
      }

      function scan() {
        scheduled = false;
        var anchors = document.querySelectorAll('a[href]');
        for (var index = 0; index < anchors.length; index += 1) {
          var link = sourceLink(anchors[index]);
          if (link) { decorate(anchors[index], CARDS[link.token], link.web); }
        }
      }

      function scheduleScan() {
        if (scheduled) { return; }
        scheduled = true;
        requestAnimationFrame(scan);
      }

      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', scan);
      } else {
        scan();
      }
      if (document.documentElement && typeof MutationObserver === 'function') {
        new MutationObserver(scheduleScan).observe(document.documentElement, { childList: true, subtree: true });
      }
    })();
    """#
}

extension MCPDataStore {
    /// What the library says about a source a site links, or nil when no
    /// source answers to the token. The same resolution as a chat citation:
    /// the id, or a unique prefix of it.
    func siteSourceCard(forToken token: String) async -> SiteSourceCards.Lookup? {
        guard let store = try? knowledgeStore(),
              let sourceID = try? store.resolveSourceID(forLinkToken: token),
              let article = try? store.loadSourceForSync(sourceID) else { return nil }
        return await siteSourceLookup(for: article)
    }

    /// What the library says about the web addresses a site links — a paper by
    /// its DOI or arXiv page, a video, an episode — keyed by the address as
    /// the page wrote it, only where an active source answers. The matching
    /// is the Doc reference cards' (`activeSourceID(forReferenceURL:)`): the
    /// address as saved or normalized, the DOI, the arXiv id. The site's own
    /// library is asked first — the publisher's, whose ids the pages would
    /// otherwise carry — and then its team's when it has one, so a paper the
    /// team holds draws its card too. A source linked under two addresses is
    /// rendered once.
    func siteSourceCards(forWebAddresses addresses: [String], teamID: String?) async -> [String: SiteSourceCards.Lookup] {
        guard !addresses.isEmpty, let store = try? knowledgeStore() else { return [:] }
        var lookups: [String: SiteSourceCards.Lookup] = [:]
        var bySource: [String: SiteSourceCards.Lookup] = [:]
        for address in addresses {
            guard let sourceID = store.activeSourceID(forReferenceURL: address)
                ?? teamID.flatMap({ store.activeSourceID(forReferenceURL: address, teamID: $0) }) else { continue }
            if let known = bySource[sourceID] {
                lookups[address] = known
                continue
            }
            guard let article = try? store.loadSourceForSync(sourceID) else { continue }
            let lookup = await siteSourceLookup(for: article)
            bySource[sourceID] = lookup
            lookups[address] = lookup
        }
        return lookups
    }

    private func siteSourceLookup(for article: StudioArticle) async -> SiteSourceCards.Lookup {
        let chat = ChatSourceCard(article: article)
        let card = SiteSourceCards.Card(
            sourceID: article.id,
            title: chat.title,
            subtitle: SiteSourceCards.subtitle(for: article, chat: chat),
            kind: chat.kind,
            glyph: chat.glyph,
            url: SiteSourceCards.publicURL(for: article),
            thumbnail: nil,
            thumbnailURL: chat.thumbnailURL
        )
        return SiteSourceCards.Lookup(
            card: card,
            thumbnailJPEG: await SiteSourceCards.thumbnailJPEG(for: article)
        )
    }
}

// MARK: - Several slides in one

/// Looks, in what a save just wrote, for controls that swap one slide's content
/// for another's: tabs, named parts, numbered steps, Next and Back. It never
/// refuses a save; the answer carries the rule and what was found, so the
/// assistant splits the slide before it finishes. A slider, a toggle, a play
/// button or a build-up is not a sign. The hosted server's twin is
/// `slide-check.ts`, with the same patterns.
enum SlideCheck {
    struct Finding: Equatable {
        var path: String
        var signs: [String]
    }

    /// A pattern, how many times it must match before it means parts, and what
    /// it is called in the answer. With a group, only different matches count.
    private static let patterns: [(pattern: String, least: Int, name: String)] = [
        (#"\brole\W{1,5}tab(?:list|panel)?\b"#, 1, "tabs"),
        (#"\baria-current\W{1,5}step\b"#, 1, "numbered steps"),
        (#"<(?:button|a)\b[^>]*\bdata-(?:tab|part|step|panel|page|slide|view)\s*=\s*["']?([^"'\s>]+)"#, 2, "buttons that open different parts"),
        (#"\bdata-to\s*=\s*["']part-([^"'\s>]+)"#, 2, "buttons that open different parts"),
        (#"<button\b[^>]*\baria-controls\s*=\s*["']([^"']+)"#, 2, "buttons that open different parts"),
        (#"\bonclick\s*=\s*["'](?:show|open|go)(?:To)?(?:Tab|Part|Step|Panel|Page|Slide|View)\w*\(([^)]*)"#, 2, "buttons that open different parts"),
    ]

    static func holdsSlide(path: String, text: String) -> Bool {
        isPage(path) && text.range(of: #"\sdata-canvas\b"#, options: .regularExpression) != nil
    }

    static func signs(in text: String) -> [String] {
        var found: [String] = []
        for sign in patterns where !found.contains(sign.name) {
            guard let regex = try? NSRegularExpression(pattern: sign.pattern, options: .caseInsensitive) else { continue }
            let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            let different = Set(matches.compactMap { match in
                Range(match.numberOfRanges > 1 ? match.range(at: 1) : match.range, in: text).map { String(text[$0]) }
            })
            if different.count >= sign.least { found.append(sign.name) }
        }
        let buttons = { (words: String) in
            text.range(of: #"<button\b[^>]*>[\s‹›←→«»]*(?:"# + words + #")\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        }
        if buttons("Next"), buttons("Back|Previous|Prev") { found.append("Next and Back") }
        return found
    }

    /// The slides and slide scripts among the files a save wrote, with what was
    /// found in them. Nil when the save touched no slide.
    static func findings(files: [(path: String, text: String)], written: Set<String>) -> [Finding]? {
        let isStory = files.contains { $0.path == ConceptStory.fileName }
        guard isStory || files.contains(where: { holdsSlide(path: $0.path, text: $0.text) }) else { return nil }
        // A story's page is written by ForeverLM; its slides are in the drawings.
        let slides = files.filter { file in
            guard written.contains(file.path), !SiteSourceCards.isGenerated(file.path) else { return false }
            if isStory { return file.path == ConceptStory.fileName || isScript(file.path) }
            return isScript(file.path) || holdsSlide(path: file.path, text: file.text)
        }
        guard !slides.isEmpty else { return nil }
        return slides.compactMap { file in
            let found = Self.signs(in: file.text)
            return found.isEmpty ? nil : Finding(path: file.path, signs: found)
        }
    }

    static func findings(for saved: MCPDataStore.SiteSave) -> [Finding]? {
        let files = texts(of: saved.files)
        return findings(files: files, written: Set(files.map(\.path)).subtracting(saved.kept))
    }

    /// The files of a slide that is an item of its own (`save_slides`).
    static func findings(in slide: [SiteFile]) -> [Finding] {
        let files = texts(of: slide)
        return findings(files: files, written: Set(files.map(\.path))) ?? []
    }

    private static func texts(of files: [SiteFile]) -> [(path: String, text: String)] {
        files.compactMap { file in
            guard isPage(file.path) || isScript(file.path) || file.path == ConceptStory.fileName,
                  let text = String(data: file.data, encoding: .utf8) else { return nil }
            return (file.path, text)
        }
    }

    /// What the answer of a save carries: the rule for any slide, and what looks
    /// like several slides in one.
    static func fields(for saved: MCPDataStore.SiteSave) -> [String: Any] {
        guard let findings = Self.findings(for: saved) else { return [:] }
        var fields: [String: Any] = ["slide_rule": Prompts.oneSlideRule]
        if !findings.isEmpty {
            fields["slide_check"] = findings.prefix(12).map { ["path": $0.path, "found": $0.signs.joined(separator: ", ")] }
        }
        return fields
    }

    static func sentence(for saved: MCPDataStore.SiteSave) -> String {
        guard let findings = Self.findings(for: saved), !findings.isEmpty else { return "" }
        return " " + sentence(findings)
    }

    static func sentence(_ findings: [Finding]) -> String {
        let shown = findings.prefix(4).map { "\($0.path) (\($0.signs.joined(separator: ", ")))" }.joined(separator: "; ")
        let rest = findings.count > 4 ? "; and \(findings.count - 4) more" : ""
        return "This looks like several slides in one: \(shown)\(rest). If you made these controls and they swap in other content, fix it before you finish: make each part a slide of its own, under this one. If they only bring the one picture to life, keep them. If they were there before and the learner asked for something else, leave them and tell the learner."
    }

    private static func isPage(_ path: String) -> Bool {
        ["html", "htm"].contains((path as NSString).pathExtension.lowercased())
    }

    private static func isScript(_ path: String) -> Bool {
        ["js", "mjs"].contains((path as NSString).pathExtension.lowercased())
    }
}
