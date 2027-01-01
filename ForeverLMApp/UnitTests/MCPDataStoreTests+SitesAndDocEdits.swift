// MCPDataStoreTests: sites, linked pages, adopt_page, edit_doc and Notebook archive and summary.

import Testing
import AppKit
import Foundation
import PDFKit
import SQLite3
@testable import ForeverLM

#if os(macOS)

extension MCPDataStoreTests {
    @Test("A player can read a saved media file in order without changing ordinary site reads")
    func mcpReadSiteFileChunks() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let media = Data(repeating: 0, count: 800_002)
        let saved = try parseJSON(try await store.saveSite(
            site: nil, title: "Waves", html: "<video src=\"wave.mp4\"></video>",
            files: [["path": "wave.mp4", "content_base64": media.base64EncodedString()]],
            repository: nil, repositoryPath: nil, ref: nil, homeNotebookID: nil, notebookIDs: []
        ))
        let id = try #require(saved["site_id"] as? String)
        var joined = ""
        var offset = 0
        while offset < media.count {
            let part = try parseJSON(try await store.readSiteFile(site: id, path: "wave.mp4", byteOffset: offset))
            #expect(part["byte_offset"] as? Int == offset)
            #expect(part["bytes"] as? Int == media.count)
            joined += try #require(part["content_base64"] as? String)
            guard let next = part["next_byte_offset"] as? Int else { break }
            try #require(next > offset && next < media.count && next.isMultiple(of: 3))
            offset = next
        }
        #expect(offset > 0)
        #expect(Data(base64Encoded: joined) == media)
        for invalid in [-1, media.count, Int.max] {
            await #expect(throws: MCPError.self) {
                try await store.readSiteFile(site: id, path: "wave.mp4", byteOffset: invalid)
            }
        }
        await #expect(throws: MCPError.self) {
            try await store.readSiteFile(site: id, path: nil, byteOffset: 0)
        }
    }

    @Test("save_site keeps the files in the library with a text copy, and nothing goes on the web")
    func mcpSaveSite() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }

        // The files are checked before anything is stored.
        for (html, files, message) in [
            (nil as String?, nil as [Any]?, "Pass the site's files"),
            (nil, [["path": "about.html", "content": "<p>"]] as [Any], "needs an index.html"),
            ("<h1>", [["path": "../x.css", "content": "p{}"]] as [Any], "not a file path"),
            ("<h1>", [["path": "index.html", "content": "<p>"]] as [Any], "entry page once"),
            ("<h1>", [["path": "a.css", "content": "p{}", "content_base64": "cHt9"]] as [Any], "exactly one of"),
        ] {
            do {
                _ = try await store.saveSite(site: nil, title: "Mito", html: html, files: files, repository: nil, repositoryPath: nil, ref: nil, homeNotebookID: nil, notebookIDs: [])
                Issue.record("save_site accepted \(message)")
            } catch {
                #expect(error.localizedDescription.contains(message), "\(error.localizedDescription)")
            }
        }
        #expect(try await store.notebookFileStorage.loadArtifacts(notebookID: nil).isEmpty)

        // Saving needs no account: the site is the library's. html
        // becomes index.html, the entry is a ForeverLM site at its library
        // address, and the visible text is its copy.
        let saved = try parseJSON(try await store.saveSite(
            site: nil, title: "  Mito   Landscape ", html: "<!doctype html><html><head><title>Mito</title><style>h1{}</style></head><body><h1>Mito Landscape</h1><p>Forty &amp; one companies.</p><script>x()</script></body></html>",
            files: [["path": "./css/site.css", "content": "h1{color:red}"], ["path": "img/dot.png", "content_base64": "iVBORw0KGgo="]],
            repository: nil, repositoryPath: nil, ref: nil, homeNotebookID: nil, notebookIDs: []
        ))
        #expect(saved["status"] as? String == "saved")
        let docID = try #require(saved["site_id"] as? String)
        #expect(saved["url"] as? String == "foreverlm-site://\(docID)/")
        #expect(saved["files"] as? Int == 3)
        #expect(saved["file_paths"] as? [String] == ["index.html", "css/site.css", "img/dot.png"])
        #expect((saved["message"] as? String)?.contains("never puts a site on the web") == true)
        let doc = try #require(saved["doc"] as? [String: Any])
        #expect(doc["id"] as? String == docID)
        #expect(doc["kind"] as? String == "foreverlm_site")
        #expect(doc["linked_url"] as? String == "foreverlm-site://\(docID)/")
        #expect(doc["read_only"] as? Bool == true)
        #expect(doc["title"] as? String == "Mito Landscape")
        let onDisk = try #require(try await store.notebookFileStorage.localSiteFiles(artifactID: docID))
        #expect(onDisk.map(\.path) == ["css/site.css", "img/dot.png", "index.html"])
        #expect(onDisk.first { $0.path == "img/dot.png" }?.data == Data(base64Encoded: "iVBORw0KGgo=")!)
        let copy = try parseJSON(try await store.readArtifact(artifactID: docID))
        let body = try #require(copy["markdown"] as? String)
        #expect(body.contains("Mito Landscape"))
        #expect(body.contains("Forty & one companies."))
        #expect(!body.contains("x()"))
        let artifacts = try await store.notebookFileStorage.loadArtifacts(notebookID: nil)
        #expect(artifacts.count == 1)
        #expect(artifacts.first?.section == .sites)
        #expect(artifacts.first?.linkedKind == .foreverlmSite)

        // An update by id or by its library address changes only the files it
        // passes; the rest are kept from the library.
        for handle in [docID, "foreverlm-site://\(docID)/css/site.css"] {
            let updated = try parseJSON(try await store.saveSite(
                site: handle, title: nil, html: "<h1>Version two</h1>", files: nil,
                repository: nil, repositoryPath: nil, ref: nil, homeNotebookID: nil, notebookIDs: []
            ))
            #expect(updated["status"] as? String == "updated", Comment(rawValue: handle))
            #expect(updated["site_id"] as? String == docID, Comment(rawValue: handle))
            #expect(updated["kept_files"] as? [String] == ["css/site.css", "img/dot.png"], Comment(rawValue: handle))
            #expect((updated["message"] as? String)?.contains("2 stored files were kept unchanged: css/site.css, img/dot.png") == true, Comment(rawValue: handle))
        }
        #expect(try await store.notebookFileStorage.loadArtifacts(notebookID: nil).first?.title == "Mito Landscape", "an update without a title keeps the entry's")
        #expect((try parseJSON(try await store.readArtifact(artifactID: docID))["markdown"] as? String)?.contains("Version two") == true)
        do {
            _ = try await store.saveSite(site: "nowhere-at-all", title: nil, html: "<h1>", files: nil, repository: nil, repositoryPath: nil, ref: nil, homeNotebookID: nil, notebookIDs: [])
            Issue.record("an unknown site was updated")
        } catch {
            #expect(error.localizedDescription.contains("No site of yours is named nowhere-at-all"))
        }

        // Files from a repository: read through the injected reader, the
        // commit recorded, skipped files named; no index.html is a refusal.
        let reader: MCPDataStore.SiteRepositoryReader = { repository, path, ref in
            #expect(repository == "acme/site")
            #expect(path == "public")
            #expect(ref == "main")
            return MCPDataStore.SiteRepositoryRead(
                files: [SiteFile(path: "index.html", data: Data("<h1>From git</h1>".utf8)), SiteFile(path: "app.js", data: Data("1".utf8))],
                source: SiteRepositorySource(repository: "acme/site", ref: "main", path: "public", commit: "abc123abc123"),
                skipped: ["public/logo.png (binary)"]
            )
        }
        let fromRepo = try parseJSON(try await store.saveSite(
            site: nil, title: "Acme", html: nil, files: nil, repository: "acme/site", repositoryPath: "public", ref: "main",
            homeNotebookID: nil, notebookIDs: [], readRepository: reader
        ))
        #expect(fromRepo["status"] as? String == "saved")
        #expect((fromRepo["source"] as? [String: Any])?["commit"] as? String == "abc123abc123")
        #expect((fromRepo["skipped"] as? [String]) == ["public/logo.png (binary)"])
        #expect((fromRepo["message"] as? String)?.contains("commit abc123abc123") == true)
        do {
            _ = try await store.saveSite(
                site: nil, title: "Acme", html: "<h1>", files: nil, repository: "acme/site", repositoryPath: nil, ref: nil,
                homeNotebookID: nil, notebookIDs: [], readRepository: reader
            )
            Issue.record("files and a repository were both accepted")
        } catch {
            #expect(error.localizedDescription.contains("not both"))
        }
        let noIndex: MCPDataStore.SiteRepositoryReader = { _, _, _ in
            MCPDataStore.SiteRepositoryRead(files: [SiteFile(path: "README.md", data: Data("x".utf8))], source: SiteRepositorySource(repository: "acme/site"), skipped: [])
        }
        do {
            _ = try await store.saveSite(
                site: nil, title: "Acme", html: nil, files: nil, repository: "acme/site", repositoryPath: nil, ref: nil,
                homeNotebookID: nil, notebookIDs: [], readRepository: noIndex
            )
            Issue.record("a repository without index.html was saved")
        } catch {
            #expect(error.localizedDescription.contains("No index.html"))
        }

        // read_site_file reads the library.
        let read = try parseJSON(try await store.readSiteFile(site: docID, path: "/css/site.css"))
        #expect(read["content"] as? String == "h1{color:red}")
        #expect(read["content_type"] as? String == "text/css")

        let toolNames = Set(MCPToolRegistry.shared.tools.map(\.name))
        #expect(toolNames.isSuperset(of: ["save_site", "read_site_file", "replace_site_text"]))
        #expect(toolNames.isDisjoint(with: ["publish_site", "unpublish_site"]), "sites are not put on the web")
    }

    /// `list_source_artifacts`, the tool behind the app's Linked in menu.
    @Test("A folder becomes the whole site: hidden files and outside links are left out, a collection gets a start page, and saving it again replaces every file")
    func mcpSaveSiteFromFolder() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let fm = FileManager.default
        let folder = URL(fileURLWithPath: tmpPath).appendingPathComponent("walkthroughs", isDirectory: true)
        let outside = URL(fileURLWithPath: tmpPath).appendingPathComponent("secret.txt")
        try fm.createDirectory(at: folder.appendingPathComponent("coral"), withIntermediateDirectories: true)
        try fm.createDirectory(at: folder.appendingPathComponent("models"), withIntermediateDirectories: true)
        try fm.createDirectory(at: folder.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try Data("<title>Coral &amp; friends</title><link rel=stylesheet href=../shared.css>".utf8).write(to: folder.appendingPathComponent("coral/index.html"))
        try Data("<p>no title</p>".utf8).write(to: folder.appendingPathComponent("models/index.html"))
        try Data("p{}".utf8).write(to: folder.appendingPathComponent("shared.css"))
        try Data("x".utf8).write(to: folder.appendingPathComponent(".DS_Store"))
        try Data("x".utf8).write(to: folder.appendingPathComponent(".git/HEAD"))
        try Data("x".utf8).write(to: folder.appendingPathComponent("my notes.txt"))
        try Data("key".utf8).write(to: outside)
        try fm.createSymbolicLink(at: folder.appendingPathComponent("leak.txt"), withDestinationURL: outside)

        let read = try MCPDataStore.folderSiteFiles(at: folder)
        #expect(read.files.map(\.path) == ["index.html", "coral/index.html", "models/index.html", "shared.css"])
        #expect(read.wroteStartPage)
        #expect(read.skipped.count == 2)
        #expect(read.skipped.contains { $0.hasPrefix("my notes.txt") })
        #expect(read.skipped.contains { $0.hasPrefix("leak.txt") })
        let start = String(decoding: read.files[0].data, as: UTF8.self)
        #expect(start.contains("<a href=\"coral/index.html\">Coral &amp; friends</a>"))
        #expect(start.contains("<a href=\"models/index.html\">models</a>"))

        // No page anywhere is refused.
        let empty = URL(fileURLWithPath: tmpPath).appendingPathComponent("empty", isDirectory: true)
        try fm.createDirectory(at: empty, withIntermediateDirectories: true)
        try Data("p{}".utf8).write(to: empty.appendingPathComponent("a.css"))
        #expect(throws: MCPError.self) { try MCPDataStore.folderSiteFiles(at: empty) }

        // Saved from a picked folder with no title, it is named by the folder.
        let saved = try await store.saveSiteFiles(
            site: nil, title: nil, html: nil, files: nil,
            repository: nil, repositoryPath: nil, ref: nil,
            chosenFolder: folder,
            removeFiles: [], replaceAll: false,
            homeNotebookID: nil, notebookIDs: [], readRepository: nil
        )
        #expect(saved.created)
        #expect(saved.artifact.title == "walkthroughs")
        #expect(try await store.notebookFileStorage.readLocalSiteFile(artifactID: saved.artifact.id, path: "shared.css") == Data("p{}".utf8))

        // A folder with its own index.html is named by that page; saving it
        // again over the site replaces every file.
        try fm.removeItem(at: folder.appendingPathComponent("models"))
        try Data("<title>FM walkthroughs</title>".utf8).write(to: folder.appendingPathComponent("index.html"))
        let again = try await store.saveSiteFiles(
            site: saved.artifact.id, title: nil, html: nil, files: nil,
            repository: nil, repositoryPath: nil, ref: nil,
            chosenFolder: folder,
            removeFiles: [], replaceAll: false,
            homeNotebookID: nil, notebookIDs: [], readRepository: nil
        )
        #expect(!again.created)
        #expect(again.artifact.title == "walkthroughs")
        #expect(again.removed == ["models/index.html"])
        #expect(try await store.notebookFileStorage.readLocalSiteFile(artifactID: saved.artifact.id, path: "models/index.html") == nil)

        // A folder and inline files together are refused.
        do {
            _ = try await store.saveSite(site: nil, title: "X", html: "<p>", files: nil, repository: nil, repositoryPath: nil, ref: nil, folder: folder.path, homeNotebookID: nil, notebookIDs: [])
            Issue.record("save_site accepted a folder and html together")
        } catch {
            #expect(error.localizedDescription.contains("one way"))
        }
    }

    @Test("list_source_artifacts lists the Docs and animations linked to a source, and how")
    func mcpListSourceArtifacts() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let dbPath = URL(fileURLWithPath: tmpPath).appendingPathComponent("knowledge.db").path
        try insertSource(dbPath: dbPath, id: "paper-1", title: "The paper", content: "Body of the paper.", url: "https://doi.org/10.1000/paper-1")
        try insertSource(dbPath: dbPath, id: "other-1", title: "Other", content: "Body.", url: "https://example.com/other")
        SourceArtifactCitationCache.shared.removeAll()

        let animation = try await store.notebookFileStorage.createLinkedArtifact(
            url: URL(string: "foreverlm-site://anim/")!, title: "The animation",
            homeNotebookID: nil, linkedNotebookIDs: [], kind: .animation, sourceIDs: ["paper-1"]
        )
        let citing = try await store.notebookFileStorage.createArtifact(
            title: "Citing Doc", homeNotebookID: nil, linkedNotebookIDs: [],
            markdown: "- [The paper](https://doi.org/10.1000/paper-1) — cited"
        ).artifact
        _ = try await store.notebookFileStorage.createArtifact(
            title: "Unrelated", homeNotebookID: nil, linkedNotebookIDs: [], markdown: "Nothing linked."
        )

        let payload = try parseJSON(try await store.listSourceArtifacts(sourceID: "paper-1"))
        #expect(payload["source_id"] as? String == "paper-1")
        #expect(payload["source_title"] as? String == "The paper")
        #expect(payload["artifact_count"] as? Int == 2)
        let entries = try #require(payload["artifacts"] as? [[String: Any]])
        let byID = Dictionary(uniqueKeysWithValues: entries.map { ($0["artifact_id"] as? String ?? "", $0) })
        #expect(Set(byID.keys) == [animation.id, citing.id])
        #expect(byID[animation.id]?["linked_by"] as? [String] == ["grounded"])
        #expect(byID[animation.id]?["kind"] as? String == "animation")
        #expect(byID[animation.id]?["url"] as? String == "foreverlm-site://anim/")
        #expect(byID[citing.id]?["linked_by"] as? [String] == ["cited"])
        #expect(byID[citing.id]?["kind"] as? String == "markdown")

        // By the paper's own address, and an empty answer for a source nothing links to.
        let byAddress = try parseJSON(try await store.listSourceArtifacts(sourceID: "https://doi.org/10.1000/paper-1"))
        #expect(byAddress["artifact_count"] as? Int == 2)
        let none = try parseJSON(try await store.listSourceArtifacts(sourceID: "other-1"))
        #expect(none["artifact_count"] as? Int == 0)
        #expect((none["guidance"] as? String)?.contains("Nothing links") == true)
        do {
            _ = try await store.listSourceArtifacts(sourceID: "no-such-source")
            Issue.record("an unknown source went through")
        } catch let error as MCPError {
            #expect(error.localizedDescription.contains("list_sources"))
        }
    }

    /// `replace_site_text`, the tool behind the app's Change action on a
    /// selection in an open Site: the passage is found in the page's source in
    /// the library, changed in place, and saved with every other file kept; a
    /// passage the page has twice, or not at all, is refused.
    @Test("replace_site_text changes one passage of a page in the library and keeps every other file")
    func mcpReplaceSiteText() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let saved = try parseJSON(try await store.saveSite(
            site: nil, title: "Atlas",
            html: "<!doctype html><html><body><p class=\"kicker\">COMPOUNDS WITHOUT A DEVELOPER</p><h2>Real pharmacology, no one carrying it</h2><p>the atlas</p><p>the atlas</p></body></html>",
            files: [["path": "about.html", "content": "<h1>About &amp; more</h1>"], ["path": "css/site.css", "content": "h1{}"]],
            repository: nil, repositoryPath: nil, ref: nil, homeNotebookID: nil, notebookIDs: []
        ))
        let siteID = try #require(saved["site_id"] as? String)
        func page(_ path: String) async throws -> String {
            let data = try #require(try await store.notebookFileStorage.readLocalSiteFile(artifactID: siteID, path: path))
            return try #require(String(data: data, encoding: .utf8))
        }

        // The screenshot case: a kicker and the heading under it, two elements.
        // No account is needed: the site is the library's.
        let changed = try parseJSON(try await store.replaceSiteText(
            site: siteID, find: "COMPOUNDS WITHOUT A DEVELOPER\nReal pharmacology, no one carrying it",
            replace: "COMPOUNDS WITHOUT AN OWNER\nReal pharmacology, nobody carrying it", path: nil
        ))
        #expect(changed["status"] as? String == "changed")
        #expect(changed["path"] as? String == "index.html")
        #expect(changed["url"] as? String == "foreverlm-site://\(siteID)/")
        #expect((changed["diff"] as? String)?.hasPrefix("- COMPOUNDS WITHOUT A DEVELOPER / Real pharmacology, no one carrying it") == true)
        #expect(try await store.notebookFileStorage.localSiteFilePaths(artifactID: siteID)?.filter { !SiteSourceCards.isGenerated($0) } == ["about.html", "css/site.css", "index.html"], "every other file is kept")
        let html = try await page("index.html")
        #expect(html.contains("<p class=\"kicker\">COMPOUNDS WITHOUT AN OWNER</p><h2>Real pharmacology, nobody carrying it</h2>"))
        #expect(html.contains("<p>the atlas</p><p>the atlas</p>"), "nothing else moved")

        // Another page by its library address, with an entity in the source.
        let about = try parseJSON(try await store.replaceSiteText(
            site: siteID, find: "About & more", replace: "About & less", path: "foreverlm-site://\(siteID)/about.html"
        ))
        #expect(about["path"] as? String == "about.html")
        #expect(about["url"] as? String == "foreverlm-site://\(siteID)/about.html")
        #expect(try await page("about.html") == "<h1>About &amp; less</h1>")

        // Twice on the page: refused with the count; absent: refused; a missing file: refused.
        do {
            _ = try await store.replaceSiteText(site: siteID, find: "the atlas", replace: "an atlas", path: nil)
            Issue.record("an ambiguous passage went through")
        } catch let error as MCPError {
            #expect(error.localizedDescription.contains("appears 2 times"))
        }
        do {
            _ = try await store.replaceSiteText(site: siteID, find: "Not on the page", replace: "x", path: nil)
            Issue.record("an absent passage went through")
        } catch let error as MCPError {
            #expect(error.localizedDescription.contains("not found in the page's source"))
        }
        do {
            _ = try await store.replaceSiteText(site: siteID, find: "the atlas", replace: "x", path: "missing.html")
            Issue.record("a missing file went through")
        } catch let error as MCPError {
            #expect(error.localizedDescription.contains("has no file missing.html"))
        }

    }

    @Test("A folder of slides is saved in parts, each slide once")
    func slidesFromFolder() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("slides-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func write(_ path: String, _ text: String) throws {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        try write("shared/deck.css", "h1{color:teal}")
        for key in ["a", "b", "c"] { try write("\(key)/index.html", "<h1>Slide \(key)</h1>") }
        try write("slides.json", """
        {"shared": "shared", "slides": [{"key": "a", "title": "A", "folder": "a"},
          {"key": "b", "title": "B", "folder": "b", "under": "a"}, {"key": "c", "title": "C", "folder": "c", "under": "b"}]}
        """)

        let first = try parseJSON(try await store.saveSlides(inFolder: folder, onCanvas: false, limit: 2))
        #expect(first["saved"] as? Int == 2 && first["remaining"] as? Int == 1)
        let rows = try #require(first["slides"] as? [[String: Any]])
        #expect(rows.map { $0["key"] as? String } == ["a", "b"])
        let one = try await store.librarySlide(rows[0]["slide_id"] as? String)
        #expect(one.title == "A")
        #expect(try await store.notebookFileStorage.localSiteFiles(artifactID: one.id)?.contains { $0.path == "deck.css" } == true)

        let second = try parseJSON(try await store.saveSlides(inFolder: folder, onCanvas: false, limit: nil))
        #expect(second["saved"] as? Int == 1 && second["remaining"] as? Int == 0)
        let third = try parseJSON(try await store.saveSlides(inFolder: folder, onCanvas: false, limit: nil))
        #expect(third["saved"] as? Int == 0)
        #expect(try await store.notebookFileStorage.loadSlides().count == 3)

        // An entry with slide changes that one: its folder is the whole slide.
        try write("a2/index.html", "<h1>Slide a, again</h1>")
        try write("slides.json", """
        {"slides": [{"key": "a again", "title": "A2", "folder": "a2", "slide": "\(one.id)"}]}
        """)
        let fourth = try parseJSON(try await store.saveSlides(inFolder: folder, onCanvas: false, limit: nil))
        #expect(fourth["saved"] as? Int == 1 && (fourth["slides"] as? [[String: Any]])?.first?["slide_id"] as? String == one.id)
        #expect(try await store.librarySlide(one.id).title == "A2")
        #expect(try await store.notebookFileStorage.localSiteFiles(artifactID: one.id)?.contains { $0.path == "deck.css" } == false)
        #expect(try await store.notebookFileStorage.loadSlides().count == 3)

        // Under names a slide before it.
        try write("slides.json", "{\"slides\": [{\"key\": \"d\", \"title\": \"D\", \"folder\": \"a\", \"under\": \"z\"}]}")
        await #expect(throws: MCPError.self) { _ = try await store.saveSlides(inFolder: folder, onCanvas: false, limit: nil) }
    }

    @Test("Saving slides asks for a canvas only when one of them goes on it")
    func slidesOffCanvas() {
        func off(_ tool: String, _ arguments: [String: Any]) -> Bool { MCPToolRegistry.savesSlidesOffCanvas(tool, arguments) }
        #expect(off("save_slides", ["slides": [["title": "A"]]]))
        #expect(!off("save_slides", ["slides": [["title": "A"]], "on_canvas": true]))
        #expect(!off("save_slides", ["slides": [["title": "A"], ["title": "B", "under": "a"]]]))
        #expect(off("save_slides", ["folder": "~/Documents/deck"]))
        #expect(!off("save_slides", ["folder": "~/Documents/deck", "on_canvas": true]))
        #expect(off("save_slides", ["slides": [["title": "A"], ["title": "B", "under": "a"]], "deck": "deck-1"]))
        #expect(!off("move_site_slides", [:]))
    }

    @Test("A slide is saved, listed, read, changed and deleted as an item of its own, never as a site")
    func mcpSlides() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let saved = try parseJSON(try await store.saveSlides(
            [
                ["title": "How a cell reads age", "html": "<h1 id=\"head\">How a cell reads age</h1><img src=\"one.png\">", "files": [["path": "one.png", "content": "1"]]],
                ["title": "The clock", "html": "<html><head><link rel=\"stylesheet\" href=\"deck.css\"></head><body><figure id=\"clock\" data-canvas=\"The clock\"></figure></body></html>"],
            ],
            sharedFiles: [["path": "deck.css", "content": "h1{color:teal}"]], onCanvas: false
        ))
        let rows = try #require(saved["slides"] as? [[String: Any]])
        #expect(rows.map { $0["title"] as? String } == ["How a cell reads age", "The clock"])
        let id = try #require(rows.first?["slide_id"] as? String)
        #expect(rows.first?["item_id"] as? String == "slide:\(id)")

        // Its own kind, and in no list of pages or sites.
        #expect(try await store.notebookFileStorage.loadArtifacts(notebookID: nil).isEmpty)
        #expect(try await store.notebookFileStorage.loadSlides().count == 2)
        let listed = try parseJSON(try await store.listSlides(query: "CELL age", sourceID: nil, limit: nil, offset: nil))
        #expect(listed["total"] as? Int == 1)

        // A change keeps what is not passed; the card's own name reaches it too.
        _ = try await store.saveSlides([["slide": "slide:\(id)", "title": "How cells read age"]], sharedFiles: nil, onCanvas: false)
        _ = try await store.executeSlideTool(name: "edit_slide", arguments: ["slide": id, "edits": [["element_id": "head", "replace": "<h1 id=\"head\">How cells read age</h1>"]]])
        let read = try parseJSON(try await store.getSlide(id, path: nil))
        #expect(read["title"] as? String == "How cells read age")
        #expect((read["html"] as? String)?.contains("<h1 id=\"head\">How cells read age</h1>") == true)
        #expect(Set(read["file_paths"] as? [String] ?? []) == ["deck.css", "index.html", "one.png"])
        _ = try await store.restoreSiteVersion(site: id, versionID: nil)
        #expect((try parseJSON(try await store.getSlide(id, path: nil))["html"] as? String)?.contains("How a cell reads age</h1>") == true)

        // Refused, with nothing saved: two slides on one page, no title, a
        // second slide through an edit, and the tools of other kinds.
        func refused(_ expected: String, _ call: () async throws -> Void) async {
            do {
                try await call()
                Issue.record("went through: \(expected)")
            } catch {
                #expect(error.localizedDescription.contains(expected), "\(error.localizedDescription)")
            }
        }
        let two = "<figure id=\"a\" data-canvas=\"A\"></figure><figure id=\"b\" data-canvas=\"B\"></figure>"
        await refused("marks 2") { _ = try await store.saveSlides([["title": "Two", "html": two]], sharedFiles: nil, onCanvas: false) }
        await refused("title is required") { _ = try await store.saveSlides([["html": "<p>x</p>"]], sharedFiles: nil, onCanvas: false) }
        await refused("marks 2") { _ = try await store.editSiteFile(site: id, path: nil, edits: [["element_id": "head", "replace": "<h1 id=\"head\" data-canvas=\"Second\"></h1>"]]) }
        await refused("is a slide") { _ = try await store.deleteAnimation(animation: id) }
        #expect(try await store.notebookFileStorage.loadSlides().count == 2)

        _ = try await store.deleteSlide(id)
        #expect(try await store.notebookFileStorage.loadSlides().map(\.title) == ["The clock"])
        await refused("No slide of yours") { _ = try await store.getSlide(id, path: nil) }
    }

    @Test("A source a slide links in its web form is one of its sources, in a link or in the page's script")
    func slideSourcesFromWebLinks() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let knowledge = try store.knowledgeStore()
        for id in ["src-link-1", "src-script-1", "src-named-1"] {
            try Self.seedReadySource(knowledge, id: id, url: "https://example.com/\(id)", title: id, sourceType: .article)
        }
        let html = """
        <figure id="one" data-canvas="One"><a href="https://foreverlm.com/open/source/src-link-1?figure=3&amp;page=2">Study</a></figure>
        <script>document.querySelector('figure').slideSources=()=>[["Book","https://www.foreverlm.com/open/source/src-script-1"],["Gone","https://foreverlm.com/open/source/nowhere"]];
        const built = 'https://foreverlm.com/open/source/' + id, templated = `https://foreverlm.com/open/source/${id}`;</script>
        """
        let saved = try parseJSON(try await store.saveSlides([["title": "One", "html": html, "sources": ["src-named-1"]]], sharedFiles: nil, onCanvas: false))
        let row = try #require((saved["slides"] as? [[String: Any]])?.first)
        #expect(row["source_ids"] as? [String] == ["src-link-1", "src-named-1", "src-script-1"])
        #expect(row["unresolved_sources"] as? [String] == ["nowhere"])
        // The link stays as it was written.
        let read = try parseJSON(try await store.getSlide(row["slide_id"] as? String, path: nil))
        #expect((read["html"] as? String)?.contains("open/source/src-link-1?figure=3&amp;page=2\">Study</a>") == true)
    }

    @Test("edit_site_file replaces one part of a concept card's file, keeps what it replaced as a version, and restore_site_version undoes it")
    func mcpEditSiteFileAndRestore() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let dark = "<g id=\"dark\" data-recall=\"Which state does the magnet favour?\"><circle r=\"3\"/><text>Dark state</text></g>"
        let saved = try parseJSON(try await store.saveAnimation(
            animation: nil, title: "Radical pairs",
            description: "How a magnetic field shifts a radical pair toward its dark state.",
            html: """
            <!doctype html><html><head><title>Radical pairs</title><style id="theme">.dark{fill:#555}</style></head><body>
            <h1>How a magnet dims a glowing protein</h1>
            <!-- <g id="dark">an old draft</g> -->
            <svg viewBox="0 0 10 10"><g id="triplet"><circle r="2"/><text>Triplet</text></g>
            \(dark)
            <path id="arrow" d="M1 1 L2 2"/></svg>
            <script>if (1 < 2) { document.getElementById("dark"); }</script>
            </body></html>
            """,
            files: [["path": "notes.txt", "content": "kept"]],
            sources: [], homeNotebookID: nil, notebookIDs: []
        ))
        let animationID = try #require(saved["animation_id"] as? String)
        func file(_ path: String) async throws -> String {
            let data = try #require(try await store.notebookFileStorage.readLocalSiteFile(artifactID: animationID, path: path))
            return try #require(String(data: data, encoding: .utf8))
        }
        func versions() async throws -> [[String: Any]] {
            try #require(try parseJSON(try await store.listSiteVersions(site: animationID))["versions"] as? [[String: Any]])
        }
        let original = try await file("index.html")
        #expect(try await versions().isEmpty, "a new card has no earlier version")

        // The part by its id, and a piece of the file's own text, in one save.
        let bigger = "<g id=\"dark\" data-recall=\"Which state does the magnet favour?\"><circle r=\"6\"/><text>Dark state</text></g>"
        let changed = try parseJSON(try await store.editSiteFile(site: animationID, path: nil, edits: [
            ["element_id": "dark", "replace": bigger],
            ["find": "<text>Triplet</text>", "replace": "<text>Triplet state</text>"],
            ["find": "a glowing protein</h1>", "replace": "a glowing protein in the cold</h1>"],
        ]))
        #expect(changed["status"] as? String == "changed")
        #expect(changed["path"] as? String == "index.html")
        #expect(changed["animation_id"] as? String == animationID)
        #expect(changed["url"] as? String == "foreverlm-site://\(animationID)/")
        #expect((changed["changes"] as? [[String: Any]])?.map { $0["element_id"] as? String } == ["dark", nil, nil])
        let firstVersion = try #require(changed["replaced_version_id"] as? String)
        let edited = try await file("index.html")
        #expect(edited == original.replacingOccurrences(of: dark, with: bigger).replacingOccurrences(of: "<text>Triplet</text>", with: "<text>Triplet state</text>").replacingOccurrences(of: "a glowing protein</h1>", with: "a glowing protein in the cold</h1>"), "only the three parts changed")
        #expect(edited.contains("<!-- <g id=\"dark\">an old draft</g> -->"), "a commented-out element is not the element")
        #expect(try await file("notes.txt") == "kept")
        // The text copy chat reads keeps the card's description and takes the
        // page's new words (a drawing's own labels were never part of it).
        let copy = try await store.notebookFileStorage.artifactMarkdown(animationID).markdown
        #expect(copy.hasPrefix("How a magnetic field shifts a radical pair toward its dark state."))
        #expect(copy.contains("How a magnet dims a glowing protein in the cold"))
        #expect(try await versions().map { $0["version_id"] as? String } == [firstVersion])
        #expect(try await versions().first?["reason"] as? String == "edit")

        // Refused whole, with why, and nothing kept: a place found twice, no
        // such id, a place named twice or not at all, and no change.
        func refused(_ edits: [Any], _ expected: String) async {
            do {
                _ = try await store.editSiteFile(site: animationID, path: nil, edits: edits)
                Issue.record("an edit that should be refused went through: \(expected)")
            } catch {
                #expect(error.localizedDescription.contains(expected), "\(error.localizedDescription)")
            }
        }
        await refused([["find": "<circle", "replace": "<ellipse"]], "occurs 2 times")
        await refused([["element_id": "nucleus", "replace": "<g/>"]], "No element in the file has id “nucleus”")
        await refused([["find": "Triplet state", "replace": "T"], ["find": "not in the file", "replace": "x"]], "does not occur in the file")
        await refused([["find": "x", "element_id": "dark", "replace": "y"]], "names its place twice")
        await refused([["replace": "y"]], "names no place")
        await refused([["find": "Triplet state"]], "has no replace")
        await refused([["find": "Triplet state", "replace": "Triplet state"]], "Nothing changed")
        await refused([], "edits is required")
        #expect(try await file("index.html") == edited, "a refused call changes nothing, its earlier edits included")
        #expect(try await versions().count == 1)

        // "Undo that": the newest version is the card again, and the files it
        // replaced are kept, so the undo is undone the same way.
        let undone = try parseJSON(try await store.restoreSiteVersion(site: animationID, versionID: nil))
        #expect(undone["status"] as? String == "restored")
        #expect((undone["restored_version"] as? [String: Any])?["version_id"] as? String == firstVersion)
        let redoVersion = try #require(undone["replaced_version_id"] as? String)
        #expect(try await file("index.html") == original)
        #expect(try await file("notes.txt") == "kept")
        let restoredCopy = try await store.notebookFileStorage.artifactMarkdown(animationID).markdown
        #expect(restoredCopy.hasPrefix("How a magnetic field shifts"))
        #expect(restoredCopy.contains("How a magnet dims a glowing protein"))
        #expect(!restoredCopy.contains("in the cold"))
        #expect(try await versions().map { $0["reason"] as? String } == ["restore", "edit"])
        let redone = try parseJSON(try await store.restoreSiteVersion(site: animationID, versionID: redoVersion))
        #expect(redone["status"] as? String == "restored")
        #expect(try await file("index.html") == edited)
        do {
            _ = try await store.restoreSiteVersion(site: animationID, versionID: "0-edit")
            Issue.record("a version this Mac does not keep was restored")
        } catch {
            #expect(error.localizedDescription.contains("Version not found"))
        }

        // The registry lists and gates the three tools.
        let names = Set(MCPToolRegistry.shared.tools.map(\.name))
        #expect(names.isSuperset(of: ["edit_site_file", "list_site_versions", "restore_site_version"]))
        #expect(MCPToolRegistry.storeGateMode(for: "list_site_versions") == .shared)
        for tool in ["save_site", "replace_site_text", "edit_site_file", "edit_card_story", "restore_site_version"] {
            #expect(MCPToolRegistry.storeGateMode(for: tool) == .exclusive)
        }
    }

    @Test("a story made of cards is checked when saved, read card by card, and changed all together or not at all")
    func mcpCardStory() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        func save(_ story: String, animation: String? = nil) async throws -> [String: Any] {
            try parseJSON(try await store.saveAnimation(
                animation: animation, title: "How a cell makes ATP", description: "The motor that makes ATP, from its protons to its product.",
                html: nil,
                files: [["path": "story.json", "content": story]]
                    + ConceptStorySample.files.filter { !["story.json", "index.html"].contains($0.path) }.map { ["path": $0.path, "content": $0.text] },
                sources: [], replaceAll: animation != nil, homeNotebookID: nil, notebookIDs: []
            ))
        }
        // A new set of cards is a deck of slides; only a story saved before is changed here.
        do {
            _ = try await save(ConceptStorySample.json)
            Issue.record("a new story of cards was saved")
        } catch {
            #expect(error.localizedDescription.contains("save_slide_deck"), "\(error.localizedDescription)")
        }
        let animationID = try #require(try parseJSON(try await store.saveAnimation(
            animation: nil, title: "How a cell makes ATP", description: "The motor that makes ATP.", html: "<p>Before</p>",
            files: nil, sources: [], homeNotebookID: nil, notebookIDs: []
        ))["animation_id"] as? String)
        // A story that names a drawing it does not have is refused, with the card that names it.
        do {
            _ = try await save(ConceptStorySample.json.replacingOccurrences(of: "\"drawing\" : \"motor\"", with: "\"drawing\" : \"turbine\""), animation: animationID)
            Issue.record("a story with a missing drawing was saved")
        } catch {
            #expect(error.localizedDescription.contains("turbine"), "\(error.localizedDescription)")
        }

        _ = try await save(ConceptStorySample.json, animation: animationID)
        func file(_ path: String) async throws -> String {
            String(decoding: try #require(try await store.notebookFileStorage.readLocalSiteFile(artifactID: animationID, path: path)), as: UTF8.self)
        }
        func copy() async throws -> String { try await store.notebookFileStorage.artifactMarkdown(animationID).markdown }
        // Its page is written from it, so search and chat read every card's words.
        #expect(try await file("index.html").contains("id=\"voltage\""))
        #expect(try await copy().hasPrefix("The motor that makes ATP"))
        #expect(try await copy().contains("about 160 millivolts apart"))

        let outline = try parseJSON(try await store.getCardStory(animation: animationID, card: nil, depth: nil))
        #expect(outline["card_count"] as? Int == ConceptStoryMap(ConceptStorySample.story).order.count)
        #expect((outline["outline"] as? String)?.contains("1.2 voltage: The membrane is charged") == true)
        #expect((outline["outline"] as? String)?.contains("[row row-measured] How the voltage is measured") == true)
        let one = try parseJSON(try await store.getCardStory(animation: animationID, card: "1.2", depth: nil))
        #expect((one["card"] as? [String: Any])?["id"] as? String == "voltage")
        #expect((one["rows_under_it"] as? String)?.contains("dyes: Dyes that follow the voltage") == true)
        // A slide of the story on the Canvas is named by its card there.
        let slide = try parseJSON(try await store.getCardStory(animation: "figure:\(animationID)/index.html#voltage", card: nil, depth: nil))
        #expect((slide["card"] as? [String: Any])?["id"] as? String == "voltage")
        // A slide of a site is no story; the refusal says how it is read.
        let site = try parseJSON(try await store.saveSite(
            site: nil, title: "Talk", html: "<div id=\"aging\">Aging</div>", files: nil,
            repository: nil, repositoryPath: nil, ref: nil, homeNotebookID: nil, notebookIDs: []
        ))
        let siteID = try #require(site["site_id"] as? String)
        do {
            _ = try await store.getCardStory(animation: "figure:\(siteID)/aging.html#aging", card: nil, depth: nil)
            Issue.record("a site was read as a story")
        } catch {
            #expect(error.localizedDescription.contains("read_site_file") && error.localizedDescription.contains("aging.html"), "\(error.localizedDescription)")
        }

        let changes: [Any] = [
            ["action": "change_card", "id": "voltage", "set": ["words": ["The inside is negative by about 170 millivolts."]]],
            ["action": "add_cards", "after": "voltage", "cards": [["title": "What the charge is used for", "words": ["It pulls protons back in."], "drawing": "cells"]]],
        ]
        let before = try await file("story.json")
        let preview = try parseJSON(try await store.editCardStory(animation: animationID, changes: changes, note: nil, preview: true))
        #expect(preview["status"] as? String == "preview")
        #expect(try await file("story.json") == before, "a preview changes nothing")
        do {
            _ = try await store.editCardStory(animation: animationID, changes: changes + [["action": "remove_cards", "ids": ["nowhere"]]], note: nil, preview: false)
            Issue.record("a change to a card that is not there went through")
        } catch {
            #expect(error.localizedDescription.contains("changes[2]"), "\(error.localizedDescription)")
        }
        #expect(try await file("story.json") == before, "all of it or none")

        let changed = try parseJSON(try await store.editCardStory(animation: animationID, changes: changes, note: nil, preview: false))
        #expect(changed["status"] as? String == "changed")
        #expect((changed["changes"] as? [String])?.count == 2)
        let version = try #require(changed["replaced_version_id"] as? String)
        #expect(try await file("index.html").contains("id=\"what-the-charge-is-used-for\""))
        #expect(try await copy().contains("about 170 millivolts"))
        #expect(try await !copy().contains("160 millivolts"))
        #expect(try await copy().hasPrefix("The motor that makes ATP"))

        // The file edited as text is checked the same way.
        do {
            _ = try await store.editSiteFile(site: animationID, path: "story.json", edits: [["find": "\"drawing\" : \"motor\"", "replace": "\"drawing\" : \"turbine\""]])
            Issue.record("an edit that breaks the story went through")
        } catch {
            #expect(error.localizedDescription.contains("turbine"), "\(error.localizedDescription)")
        }
        _ = try await store.restoreSiteVersion(site: animationID, versionID: version)
        #expect(try await copy().contains("160 millivolts"))

        // A page of the maker's own is never written over.
        _ = try await store.saveAnimation(animation: animationID, title: nil, description: nil, html: "<!doctype html><title>Own</title><p>A page of its own</p>", files: [], sources: [], homeNotebookID: nil, notebookIDs: [])
        _ = try await store.editCardStory(animation: animationID, changes: changes, note: nil, preview: false)
        #expect(try await file("index.html").contains("A page of its own"))
    }

    @Test("get_app_context names the concept card open in the Browser, the part the pointer rests on and that part's source")
    func mcpAppContextOpenConceptCard() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let dark = "<g id=\"dark\"><circle r=\"3\"/><text>Dark state</text></g>"
        let saved = try parseJSON(try await store.saveAnimation(
            animation: nil, title: "Radical pairs", description: "A radical pair and a magnet.",
            html: "<!doctype html><title>Radical pairs</title><h1>Radical pairs</h1><figure id=\"cycle\"><svg>\(dark)</svg></figure><div id=\"stage\"></div>",
            files: nil, sources: [], homeNotebookID: nil, notebookIDs: []
        ))
        let animationID = try #require(saved["animation_id"] as? String)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func page(_ pointed: MCPOpenSitePages.PointedPart?, selected: String = "") -> MCPOpenSitePages.Page {
            MCPOpenSitePages.Page(
                tabID: UUID(), siteID: animationID.lowercased(),
                address: "http://127.0.0.1:8622/\(animationID.lowercased())/",
                place: "heading in view “Radical pairs”", pointed: pointed, selectedText: selected, touchedAt: now
            )
        }
        func pointed(named: [String], rendered: String = "<circle r=\"3\"></circle>", at date: Date) -> MCPOpenSitePages.PointedPart {
            MCPOpenSitePages.PointedPart(
                element: "<circle>", label: "", text: "",
                named: named.map { MCPOpenSitePages.NamedPart(id: $0, tag: "g", label: "", text: "Dark state") },
                recallQuestion: "Which state does the magnet favour?", heading: "Radical pairs",
                renderedHTML: rendered, clicked: false, at: date
            )
        }
        let windows = MCPAppWindows.ordered(notebookIDs: [nil], frontmost: 0)

        // No site page open: the answer is the windows alone.
        let plain = try await store.getAppContextWithOpenPages(windows: windows, pages: [], now: now)
        #expect(plain == (try store.getAppContext(windows: windows)))

        // The pointer rests on a circle inside #dark inside #cycle.
        let context = try await store.getAppContextWithOpenPages(
            windows: windows,
            pages: [page(pointed(named: ["dark", "cycle"], at: now.addingTimeInterval(-4)), selected: "Dark state")],
            now: now
        )
        #expect(context.contains("- Animated slide ‘Radical pairs’ (animation_id: \(animationID)), at http://127.0.0.1:8622/\(animationID.lowercased())/"))
        #expect(context.contains("Where the page stands: heading in view “Radical pairs”"))
        #expect(context.contains("Words the learner has selected: “Dark state”"))
        #expect(context.contains("The pointer rests on (4 s ago): <circle>"))
        #expect(context.contains("In the card's quiz this part answers: “Which state does the magnet favour?”"))
        #expect(context.contains("\"dark\" <g> (\(dark.count) characters); \"cycle\" <g>"))
        #expect(context.contains("The source of \"dark\" in index.html, whole:\n  ```html\n\(dark)\n  ```"), "the innermost named part's source is the file's own text")
        #expect(context.contains("edit_site_file with site \"\(animationID)\""))
        #expect(!context.contains("That was a while ago"))

        // A part a script made is not in the file: the page's markup is given
        // as what it is, and the assistant is sent to the file.
        let scripted = try await store.getAppContextWithOpenPages(
            windows: windows,
            pages: [page(pointed(named: ["made-by-script"], rendered: "<circle r=\"9\"></circle>", at: now.addingTimeInterval(-600)))],
            now: now
        )
        #expect(scripted.contains("None of them is in index.html as written"))
        #expect(scripted.contains("<circle r=\"9\"></circle>"))
        #expect(scripted.contains("The pointer rests on (10 min ago)"))
        #expect(scripted.contains("That was a while ago"))

        // Nothing pointed at yet, and a page whose site has left the library.
        let unpointed = try await store.getAppContextWithOpenPages(windows: windows, pages: [page(nil)], now: now)
        #expect(unpointed.contains("The pointer has not rested on a part of it yet."))
        var gone = page(nil)
        gone.siteID = "no-such-site"
        #expect(try await store.getAppContextWithOpenPages(windows: windows, pages: [gone], now: now) == plain)
    }

    @Test("An update carries only the files that change: stored files are kept, remove_files drops, replace_all replaces, and read_site_file without a path lists the files")
    func mcpSaveSitePartialUpdate() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let first = try parseJSON(try await store.saveSite(
            site: nil, title: "Mitochondrial Therapeutics Atlas", html: "<h1>Atlas</h1>",
            files: [["path": "interventions.html", "content": "<table></table>"], ["path": "css/site.css", "content": "h1{}"]],
            repository: nil, repositoryPath: nil, ref: nil, homeNotebookID: nil, notebookIDs: []
        ))
        let siteID = try #require(first["site_id"] as? String)
        func paths() async throws -> [String] {
            (try await store.notebookFileStorage.localSiteFilePaths(artifactID: siteID) ?? []).filter { !SiteSourceCards.isGenerated($0) }
        }

        // One page changes; the others are kept from the library.
        let updated = try parseJSON(try await store.saveSite(
            site: siteID, title: nil, html: nil,
            files: [["path": "interventions.html", "content": "<table><tr><td>Elamipretide</td></tr></table>"]],
            repository: nil, repositoryPath: nil, ref: nil, homeNotebookID: nil, notebookIDs: []
        ))
        #expect(try await paths() == ["css/site.css", "index.html", "interventions.html"])
        #expect(updated["kept_files"] as? [String] == ["css/site.css", "index.html"])
        #expect(updated["title"] as? String == "Mitochondrial Therapeutics Atlas")
        let message = try #require(updated["message"] as? String)
        #expect(message.contains("2 stored files were kept unchanged: css/site.css, index.html"))
        #expect(message.contains("only the files that change"))

        // remove_files drops a stored file; a file both passed and removed is
        // refused, and so is removing the entry page without passing one.
        let removed = try parseJSON(try await store.saveSite(
            site: siteID, title: nil, html: nil, files: [["path": "about.html", "content": "<p>About</p>"]],
            repository: nil, repositoryPath: nil, ref: nil, removeFiles: ["/css/site.css"], homeNotebookID: nil, notebookIDs: []
        ))
        #expect(try await paths() == ["about.html", "index.html", "interventions.html"])
        #expect(removed["removed_files"] as? [String] == ["css/site.css"])
        #expect((removed["message"] as? String)?.contains("Removed: css/site.css.") == true)
        do {
            _ = try await store.saveSite(site: siteID, title: nil, html: "<h1>New</h1>", files: nil, repository: nil, repositoryPath: nil, ref: nil, removeFiles: ["index.html"], homeNotebookID: nil, notebookIDs: [])
            Issue.record("a file both passed and removed was accepted")
        } catch {
            #expect(error.localizedDescription.contains("do one or the other"))
        }
        do {
            _ = try await store.saveSite(site: siteID, title: nil, html: nil, files: [["path": "x.css", "content": "p{}"]], repository: nil, repositoryPath: nil, ref: nil, removeFiles: ["index.html"], homeNotebookID: nil, notebookIDs: [])
            Issue.record("a site without index.html was saved")
        } catch {
            #expect(error.localizedDescription.contains("would have no index.html"))
        }

        // replace_all: the passed files are the whole site.
        let replaced = try parseJSON(try await store.saveSite(
            site: siteID, title: nil, html: "<h1>Fresh</h1>", files: nil, repository: nil, repositoryPath: nil, ref: nil,
            replaceAll: true, homeNotebookID: nil, notebookIDs: []
        ))
        #expect(try await paths() == ["index.html"])
        #expect(replaced["kept_files"] == nil)
        do {
            _ = try await store.saveSite(site: siteID, title: nil, html: nil, files: [["path": "a.css", "content": "p{}"]], repository: nil, repositoryPath: nil, ref: nil, replaceAll: true, homeNotebookID: nil, notebookIDs: [])
            Issue.record("replace_all without index.html was accepted")
        } catch {
            #expect(error.localizedDescription.contains("needs an index.html"))
        }

        // A new site needs a title.
        do {
            _ = try await store.saveSite(site: nil, title: nil, html: "<h1>", files: nil, repository: nil, repositoryPath: nil, ref: nil, homeNotebookID: nil, notebookIDs: [])
            Issue.record("a new site without a title was accepted")
        } catch {
            #expect(error.localizedDescription.contains("title is required"))
        }

        // read_site_file without a path lists the files — not ForeverLM's own.
        _ = try await store.saveSite(site: siteID, title: nil, html: nil, files: [["path": "pages/two.html", "content": "<p>Two</p>"]], repository: nil, repositoryPath: nil, ref: nil, homeNotebookID: nil, notebookIDs: [])
        let listing = try parseJSON(try await store.readSiteFile(site: siteID, path: nil))
        #expect(listing["file_paths"] as? [String] == ["index.html", "pages/two.html"])
        #expect(listing["files"] as? Int == 2)
        #expect(listing["site"] as? String == siteID)
        #expect((listing["message"] as? String)?.contains("only the files that change") == true)
        do {
            _ = try await store.readSiteFile(site: "gone", path: "  ")
            Issue.record("a site the library does not hold was listed")
        } catch {
            #expect(error.localizedDescription.contains("No site, animation or slide of yours is named gone"))
        }
    }

    @Test("save_site draws the library's banner cards: each linked source's thumbnail and one card script join the files, every page loads it once, a source linked by its web address gets the same card, and a copy passed back is remade")
    func mcpSaveSiteSourceCards() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let kstore = try store.knowledgeStore()

        // A paper with its PDF on disk: the first page is the picture the
        // Sources row draws, and the metadata line is author · venue · year.
        let pdfURL = URL(fileURLWithPath: tmpPath).appendingPathComponent("levin.pdf")
        let page = NSImage(size: NSSize(width: 120, height: 160), flipped: false) { rect in
            NSColor.systemPurple.setFill()
            rect.fill()
            return true
        }
        let pdf = PDFDocument()
        pdf.insert(try #require(PDFPage(image: page)), at: 0)
        #expect(pdf.write(to: pdfURL))
        var paper = StudioArticle(
            url: "https://www.mdpi.com/2409-9287/11/1/1", title: "Ingressing Minds", sourceType: .paper,
            localFilePath: pdfURL.path, author: "Michael Levin", journal: "Philosophies", publishedYear: "2026", id: "src-levin-1"
        )
        paper.content = "Patterns in form."
        paper.wordCount = 3
        // Metadata attested, cleanup still queued: the card does not need a
        // finished import, only a source the library holds.
        let attested = paper.attestPaperMetadataExtractionAfterLLM()
        #expect(attested)
        try kstore.saveSource(paper)
        // A post with no file and no artwork: a card with the family glyph that opens its address.
        try Self.seedReadySource(kstore, id: "src-post-1", url: "https://example.com/post", title: "A post", sourceType: .article)


        let html = """
        <!doctype html><html><head><title>Crosswalk</title></head><body>
        <table><tr><td><a href="foreverlm://source/src-levin-1">Ingressing Minds</a></td><td>Primary</td></tr>
        <tr><td><a href="foreverlm://source/src-post-1">A post</a></td><td>Supporting</td></tr>
        <tr><td><a href="foreverlm://source/nope">Missing</a></td><td>Predicted</td></tr></table>
        <p>An inline <a href="foreverlm://source/src-levin-1">citation</a> stays a link.</p>
        <nav><a href="https://example.com/post">Post (menu)</a></nav>
        <p><a href="http://mdpi.com/2409-9287/11/1/1/">Ingressing Minds, by its address</a></p>
        <ul><li><a href='https://example.com/post'>A post, by address</a></li>
        <li><a href="https://example.com/elsewhere">Not in the library</a></li>
        <li><a href="pages/two.html">Own page</a></li></ul>
        </body></html>
        """
        // The cards are drawn at the save.
        let result = try parseJSON(try await store.saveSite(
            site: nil, title: "Crosswalk", html: html,
            files: [
                ["path": "pages/two.html", "content": "<p><a href=\"foreverlm://source/src-levin-1\">Again</a></p>"],
                ["path": "pages/plain.html", "content": "<p>No sources here.</p>"],
                // A stale copy of ForeverLM's own files, as a model passes read_site_file output back.
                ["path": "foreverlm/thumbnails/stale.jpg", "content_base64": "/9j/AAAA"],
                ["path": "foreverlm/source-cards.js", "content": "// old"],
            ],
            repository: nil, repositoryPath: nil, ref: nil, homeNotebookID: nil, notebookIDs: []
        ))
        #expect(result["source_cards"] as? Int == 2)
        #expect(result["unresolved_sources"] as? [String] == ["nope"], "an address the library does not hold is a link, not a missing source")
        // The web addresses the library answered to, as the pages wrote them:
        // the paper under a spelling that only normalizes to its saved address,
        // the post under its own. The site's own page and an unknown address
        // are not sources.
        #expect(result["linked_addresses"] as? [String] == ["https://example.com/post", "http://mdpi.com/2409-9287/11/1/1/"])
        #expect((result["message"] as? String)?.contains("2 of the pages' web links point at a library source") == true)
        #expect((result["message"] as? String)?.contains("2 library sources are drawn as the app's banner card") == true)
        #expect((result["message"] as? String)?.contains("No library source answers to nope") == true)
        let siteID = try #require(result["site_id"] as? String)

        // The library keeps the pages, the picture and the card script.
        let kept = try #require(try await store.notebookFileStorage.localSiteFilePaths(artifactID: siteID))
        #expect(kept == ["foreverlm/source-cards.js", "foreverlm/thumbnails/src-levin-1.jpg", "index.html", "pages/plain.html", "pages/two.html"])
        let savedFiles = try #require(try await store.notebookFileStorage.localSiteFiles(artifactID: siteID))
        let byPath = Dictionary(uniqueKeysWithValues: savedFiles.map { ($0.path, $0) })
        #expect(Set(byPath.keys) == Set(kept))
        let index = try #require(byPath["index.html"].flatMap { String(data: $0.data, encoding: .utf8) })
        let tag = "<script defer src=\"foreverlm/source-cards.js\" data-foreverlm-source-cards></script>"
        #expect(index.components(separatedBy: tag).count == 2, "the entry page loads the card script once")
        #expect(index.contains(tag + "\n</head>"), "before </head>")
        #expect(index.contains("href=\"foreverlm://source/src-levin-1\""), "the links themselves are left for the script")
        let two = try #require(byPath["pages/two.html"].flatMap { String(data: $0.data, encoding: .utf8) })
        #expect(two.contains("<script defer src=\"../foreverlm/source-cards.js\" data-foreverlm-source-cards></script>"), "a page in a folder reaches the script relatively")
        #expect(two.hasPrefix("<p>"), "a page without a head or body gets the tag at its end")
        let plain = try #require(byPath["pages/plain.html"].flatMap { String(data: $0.data, encoding: .utf8) })
        #expect(plain == "<p>No sources here.</p>", "a page that links no source is untouched")
        let jpeg = try #require(byPath["foreverlm/thumbnails/src-levin-1.jpg"]).data
        #expect(jpeg.prefix(2) == Data([0xFF, 0xD8]), "the thumbnail is a JPEG rendered from the PDF's first page")
        #expect(jpeg.count > 200)
        let script = try #require(byPath["foreverlm/source-cards.js"].flatMap { String(data: $0.data, encoding: .utf8) })
        #expect(script.contains("\"src-levin-1\":{"))
        #expect(script.contains("\"subtitle\":\"Michael Levin · Philosophies · 2026\""))
        #expect(script.contains("\"thumbnail\":\"foreverlm/thumbnails/src-levin-1.jpg\""))
        #expect(script.contains("\"url\":\"https://www.mdpi.com/2409-9287/11/1/1\""))
        #expect(script.contains("\"src-post-1\":{"))
        #expect(script.contains("\"glyph\":\"A\""))
        #expect(script.contains("\"url\":\"https://example.com/post\""))
        #expect(!script.contains("\"nope\""))
        // A card found by address is keyed by the address and opens it — the
        // author's spelling, not the library's public page — with the same
        // picture as the card found by id.
        #expect(script.contains("\"http://mdpi.com/2409-9287/11/1/1/\":{"))
        #expect(script.contains("\"https://example.com/post\":{"))
        #expect(!script.contains("elsewhere"))
        let addressCard = try #require(script.range(of: "\"http://mdpi.com/2409-9287/11/1/1/\":{").map { script[$0.upperBound...] }.map { String($0.prefix(while: { $0 != "}" })) })
        #expect(addressCard.contains("\"url\":\"http://mdpi.com/2409-9287/11/1/1/\""))
        #expect(addressCard.contains("\"thumbnail\":\"foreverlm/thumbnails/src-levin-1.jpg\""))
        #expect(script.contains("scheme === 'http:' || scheme === 'https:'"), "the served script draws a card for a linked address too")
        #expect(script.contains("closest('nav, header, footer')"), "but never inside the page's navigation")
        #expect(script.contains("messageHandlers.linkedPageSourceLinks"), "in the app the script yields to the app's own card")
        #expect(script.contains(SiteSourceCards.cardStyle.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")[0].trimmingCharacters(in: .whitespaces)))
        #expect(!script.contains("__FOREVERLM_"))

        // The saved files passed back as the next save: one tag per page,
        // one picture per source, the script remade — nothing doubles.
        let passedBack: [Any] = savedFiles.map { file -> [String: Any] in
            var entry: [String: Any] = ["path": file.path]
            if let text = String(data: file.data, encoding: .utf8), !SiteFile.looksBinary(file.data) {
                entry["content"] = text
            } else {
                entry["content_base64"] = file.data.base64EncodedString()
            }
            return entry
        }
        _ = try await store.saveSite(
            site: siteID, title: nil, html: nil, files: passedBack,
            repository: nil, repositoryPath: nil, ref: nil, homeNotebookID: nil, notebookIDs: []
        )
        let again = try #require(try await store.notebookFileStorage.localSiteFiles(artifactID: siteID))
        #expect(Set(again.map(\.path)) == Set(byPath.keys))
        let indexAgain = try #require(again.first { $0.path == "index.html" }.flatMap { String(data: $0.data, encoding: .utf8) })
        #expect(indexAgain.components(separatedBy: "data-foreverlm-source-cards").count == 2)
        #expect(indexAgain == index)

        // The pure pieces: link tokens, and the tag's placement.
        #expect(SiteSourceCards.tokens(inHTML: "<a href='foreverlm://source/a%2Db?t=4'>x</a> <a href=\"FOREVERLM://source/c#frag\">y</a> <a href=\"foreverlm://source/a-b\">z</a>") == ["a-b", "c"])
        #expect(SiteSourceCards.tokens(inHTML: "<a href=\"foreverlm://grounding/a\">x</a>") == [])
        // Web addresses: absolute http(s) hrefs as the browser reads them, once
        // each; the site's own pages and source tokens are not addresses.
        #expect(SiteSourceCards.webAddresses(inHTML: "<a href=\"https://a.com/x?y=1&amp;z=2\">x</a> <A HREF = 'HTTP://b.com/'>y</A> <a href=\"pages/two.html\">z</a> <a href=\"foreverlm://source/q\">q</a> <a class=\"k\"\n href=\"https://a.com/x?y=1&amp;z=2\">again</a> <a name=\"anchor\">no href</a>") == ["https://a.com/x?y=1&z=2", "HTTP://b.com/"])
        #expect(SiteSourceCards.injectingScript(into: "<h1>Hi</h1>", path: "a/b/c.html") == "<h1>Hi</h1>\n<script defer src=\"../../foreverlm/source-cards.js\" data-foreverlm-source-cards></script>\n")
        #expect(SiteSourceCards.injectingScript(into: "<html><body><p>x</p>\n</body></html>", path: "index.html") == "<html><body><p>x</p>\n<script defer src=\"foreverlm/source-cards.js\" data-foreverlm-source-cards></script>\n</body></html>")
        #expect(SiteSourceCards.thumbnailPath(forSourceID: "--src/α:1", taken: ["foreverlm/thumbnails/src---1.jpg"]) == "foreverlm/thumbnails/src---1-2.jpg")
        #expect(SiteSourceCards.isGenerated("FOREVERLM/Thumbnails/x.jpg"))
        #expect(!SiteSourceCards.isGenerated("foreverlm/logo.png"))

        func lookup(_ token: String) -> SiteSourceCards.Lookup? {
            let card = SiteSourceCards.Card(sourceID: token, title: token.uppercased(), subtitle: "Paper", kind: "paper", glyph: "P", url: "https://x/\(token)")
            return token == "a" ? .init(card: card, thumbnailJPEG: nil) : nil
        }

        // Addresses are asked together, once each; a match is a card that opens
        // the address the author wrote, and a miss is a link and nothing more.
        var addressed = [SiteFile(path: "index.html", data: Data("<p><a href=\"https://doi.org/10.1/x\">X</a></p><nav><a href=\"https://doi.org/10.1/x\">X</a></nav><p><a href=\"https://nowhere.example/\">N</a></p>".utf8))]
        let addressedAttachment = await SiteSourceCards.attach(to: &addressed, lookup: { _ in nil }, lookupAddresses: { addresses in
            #expect(addresses == ["https://doi.org/10.1/x", "https://nowhere.example/"])
            return ["https://doi.org/10.1/x": lookup("a")!]
        })
        #expect(addressedAttachment.addresses == ["https://doi.org/10.1/x"])
        #expect(addressedAttachment.unresolved.isEmpty)
        #expect(addressedAttachment.cards["https://doi.org/10.1/x"]?.url == "https://doi.org/10.1/x", "the card opens what the author linked, not the library's public page")
        #expect(addressedAttachment.cards["https://doi.org/10.1/x"]?.sourceID == "a")
        #expect(addressed.map(\.path) == ["index.html", SiteSourceCards.scriptPath])
        var unmatched = [SiteFile(path: "index.html", data: Data("<p><a href=\"https://nowhere.example/\">N</a></p>".utf8))]
        let unmatchedAttachment = await SiteSourceCards.attach(to: &unmatched, lookup: { _ in nil }, lookupAddresses: { _ in [:] })
        #expect(unmatchedAttachment == SiteSourceCards.Attachment())
        #expect(unmatched.map(\.path) == ["index.html"], "a site whose links are all ordinary is untouched")
    }

    @Test("adopt_page makes a linked Codex site ForeverLM's own published page, never reaching foreverlm.com in tests")
    func mcpAdoptPage() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let site = try parseJSON(try await store.linkPageArtifact(
            urlString: "mitochondrial-therapeutics-atlas.learner-1234.chatgpt.site",
            title: "Mitochondrial Therapeutics — Company Landscape", homeNotebookID: nil, notebookIDs: []
        ))
        let siteID = try #require((site["doc"] as? [String: Any])?["id"] as? String)
        _ = try await store.notebookFileStorage.replaceLinkedArtifactExport(
            artifactID: siteID, text: "MITO / LANDSCAPE\n\nCompanies."
        )

        actor Recorder {
            var calls: [(title: String, markdown: String, access: DocPageAccess, slug: String?)] = []
            func record(_ title: String, _ markdown: String, _ access: DocPageAccess, _ slug: String?) {
                calls.append((title, markdown, access, slug))
            }
        }
        let recorder = Recorder()
        let stub: @Sendable (String, String, String, DocPageAccess, String?) async throws -> PublishedDocStatus = { docID, title, markdown, access, slug in
            await recorder.record(title, markdown, access, slug)
            let address = slug ?? "abc123def456"
            return PublishedDocStatus(
                docID: docID, url: URL(string: "https://foreverlm.com/share/\(address)")!, slug: address,
                title: title, publishedAt: Date(), updatedAt: Date(), isProtected: !(access == .keep || access == .open),
                password: nil
            )
        }

        // Signed out: refused before anything changes.
        do {
            _ = try await store.adoptPageArtifact(artifactID: siteID, markdown: nil, readers: nil, slug: nil, isSignedIn: false, publish: stub)
            Issue.record("adopt_page ran signed out")
        } catch {
            #expect(error.localizedDescription.contains("Sign in with Apple"))
            #expect(error.localizedDescription.contains("still a linked Codex Site"))
        }
        let stillLinked = try parseJSON(try await store.readArtifact(artifactID: siteID))
        #expect(stillLinked["kind"] as? String == "codex_site")
        #expect(stillLinked["read_only"] as? Bool == true)
        #expect(await recorder.calls.isEmpty)

        // A Markdown Doc is not a page to adopt.
        let own = try parseJSON(try await store.createArtifact(title: "Own", homeNotebookID: nil, notebookIDs: [], markdown: "# Mine"))
        let ownID = try #require((own["doc"] as? [String: Any])?["id"] as? String)
        do {
            _ = try await store.adoptPageArtifact(artifactID: ownID, markdown: nil, readers: nil, slug: nil, isSignedIn: true, publish: stub)
            Issue.record("adopt_page accepted a Markdown Doc")
        } catch {
            #expect(error.localizedDescription.contains("already a ForeverLM Doc"))
        }
        #expect(await recorder.calls.isEmpty)

        // Signed in, with the site's real Markdown: unlinked, rewritten, published.
        let markdown = "# Mitochondrial therapeutics\n\n## Landscape\n\n- Pharming"
        let adopted = try parseJSON(try await store.adoptPageArtifact(
            artifactID: siteID, markdown: markdown, readers: ["robin@example.com"], slug: "mito-landscape",
            isSignedIn: true, publish: stub
        ))
        #expect(adopted["status"] as? String == "adopted")
        #expect(adopted["url"] as? String == "https://foreverlm.com/share/mito-landscape")
        #expect(adopted["body"] as? String == "markdown")
        #expect(adopted["source_kind"] as? String == "codex_site")
        #expect(adopted["source_url"] as? String == "https://mitochondrial-therapeutics-atlas.learner-1234.chatgpt.site/")
        #expect(adopted["restricted"] as? Bool == true)
        #expect((adopted["message"] as? String)?.contains("edit_doc") == true)
        let calls = await recorder.calls
        #expect(calls.count == 1)
        #expect(calls.first?.title == "Mitochondrial Therapeutics — Company Landscape")
        #expect(calls.first?.markdown == markdown)
        #expect(calls.first?.access == .readers(["robin@example.com"]))
        #expect(calls.first?.slug == "mito-landscape")
        let read = try parseJSON(try await store.readArtifact(artifactID: siteID))
        #expect(read["linked_url"] == nil)
        #expect((read["read_only"] as? Bool) != true)
        #expect(read["markdown"] as? String == markdown)
        #expect(read["revision"] as? String == adopted["revision"] as? String)

        // Without markdown the text copy is the body, and adopting twice is refused: it is a Doc now.
        let second = try parseJSON(try await store.linkPageArtifact(
            urlString: "claude.ai/code/artifact/A1B2C3D4-1E2F-4A5B-8C6D-7E8F9A0B1C2D",
            title: "Atlas", homeNotebookID: nil, notebookIDs: []
        ))
        let secondID = try #require((second["doc"] as? [String: Any])?["id"] as? String)
        _ = try await store.notebookFileStorage.replaceLinkedArtifactExport(artifactID: secondID, text: "# Atlas\n\nCopy.")
        let adoptedCopy = try parseJSON(try await store.adoptPageArtifact(artifactID: secondID, markdown: "  ", readers: nil, slug: nil, isSignedIn: true, publish: stub))
        #expect(adoptedCopy["body"] as? String == "text_copy")
        #expect(adoptedCopy["source_kind"] as? String == "claude_artifact")
        #expect(await recorder.calls.last?.markdown == "# Atlas\n\nCopy.")
        #expect(await recorder.calls.last?.access == .keep)
        await #expect(throws: (any Error).self) {
            _ = try await store.adoptPageArtifact(artifactID: secondID, markdown: nil, readers: nil, slug: nil, isSignedIn: true, publish: stub)
        }
        // The tool is on the server's list.
        let toolNames = Set(MCPToolRegistry.shared.tools.map(\.name))
        #expect(toolNames.contains("adopt_page"))
    }

    @Test("A doc converted to a Google Doc reads as google_doc and read-only through the doc tools")
    func mcpConvertedDocIsReadOnly() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let created = try parseJSON(try await store.createArtifact(
            title: "Own words", homeNotebookID: nil, notebookIDs: [], markdown: "# Mine\n\nKept."
        ))
        let createdDoc = try #require(created["doc"] as? [String: Any])
        let docID = try #require(createdDoc["id"] as? String)
        #expect(createdDoc["kind"] as? String == "markdown")

        // What the conversion does once Drive has the copy: the doc becomes
        // a linked doc, the Markdown staying as its body.
        _ = try await store.notebookFileStorage.linkArtifactToGoogleDoc(
            artifactID: docID,
            url: LinkedGoogleDoc.editURL(documentID: "1Conv")
        )

        let listing = try parseJSON(try await store.listArtifacts(notebookID: nil))
        let docs = try #require(listing["docs"] as? [[String: Any]])
        let listed = try #require(docs.first { $0["id"] as? String == docID })
        #expect(listed["kind"] as? String == "google_doc")
        #expect(listed["read_only"] as? Bool == true)
        #expect(listed["linked_url"] as? String == "https://docs.google.com/document/d/1Conv/edit")

        let read = try parseJSON(try await store.readArtifact(artifactID: docID))
        #expect(read["markdown"] as? String == "# Mine\n\nKept.")
        #expect(read["read_only"] as? Bool == true)
        #expect(read["linked_url"] as? String == "https://docs.google.com/document/d/1Conv/edit")
        #expect((read["guidance"] as? String)?.contains("Google Doc") == true)
        let revision = try #require(read["revision"] as? String)
        // Refused with the route: edit it in Google Docs, refresh the copy with
        // link_page, or unlink it into a Doc of ForeverLM's own.
        do {
            _ = try await store.writeArtifact(
                artifactID: docID,
                markdown: "# Rewritten",
                expectedRevision: revision
            )
            Issue.record("write_doc accepted a linked Google Doc")
        } catch {
            #expect(error.localizedDescription.contains("Google Docs"))
            #expect(error.localizedDescription.contains("unlink_page"))
        }

        // Unlinked, it is an ordinary doc again and the tools may write it.
        _ = try await store.notebookFileStorage.unlinkArtifact(artifactID: docID)
        let restored = try parseJSON(try await store.readArtifact(artifactID: docID))
        let restoredDoc = try #require(restored["doc"] as? [String: Any])
        #expect(restoredDoc["kind"] as? String == "markdown")
        #expect(restoredDoc["read_only"] as? Bool == false)
        #expect(restored["read_only"] == nil)
        let restoredRevision = try #require(restored["revision"] as? String)
        let saved = try parseJSON(try await store.writeArtifact(
            artifactID: docID,
            markdown: "# Mine\n\nRevised.",
            expectedRevision: restoredRevision
        ))
        #expect((saved["revision"] as? String) != restoredRevision)
    }

    @Test("edit_doc changes passages of a Doc in place without carrying its body")
    func mcpEditDocReplacesPassagesInPlace() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { try? FileManager.default.removeItem(atPath: tmpPath) }
        let created = try parseJSON(try await store.createArtifact(
            title: "TechBio report",
            homeNotebookID: nil,
            notebookIDs: [],
            markdown: "# TechBio\n\n## Thesis\n\nOld thesis.\n\n## Companies\n\nAlpha and Beta.\n"
        ))
        let docID = try #require((created["doc"] as? [String: Any])?["id"] as? String)
        let revision = try #require(created["revision"] as? String)

        let edited = try parseJSON(try await store.editArtifact(
            artifactID: docID,
            edits: [
                .init(find: "Old thesis.", replace: "Measurement-led thesis."),
                .init(find: "Alpha and Beta.", replace: "Alpha, Beta and Gamma."),
            ],
            append: "## Open questions\n\n- Which assays predict clinical benefit?\n",
            expectedRevision: revision
        ))
        #expect(edited["replacements"] as? Int == 2)
        #expect(edited["appended"] as? Bool == true)
        let newRevision = try #require(edited["revision"] as? String)
        #expect(newRevision != revision)
        // The result carries no body — that is the point of the tool.
        #expect(edited["markdown"] == nil)

        let read = try parseJSON(try await store.readArtifact(artifactID: docID))
        #expect(read["markdown"] as? String == "# TechBio\n\n## Thesis\n\nMeasurement-led thesis.\n\n## Companies\n\nAlpha, Beta and Gamma.\n\n## Open questions\n\n- Which assays predict clinical benefit?\n")
        #expect(read["revision"] as? String == newRevision)

        // A stale revision whose find still matches once is no refusal: the
        // edit names its own text (edit_doc applies to the newer body). The
        // rest of this test keeps to the current revision.
        #expect(edited["doc_changed_meanwhile"] == nil)
        // A find that matches nowhere, or in several places, changes nothing
        // and names the edit — a wrong guess at whitespace must not silently
        // rewrite something else.
        do {
            _ = try await store.editArtifact(
                artifactID: docID,
                edits: [.init(find: "Old thesis.", replace: "x")],
                append: nil,
                expectedRevision: newRevision
            )
            Issue.record("a missing find was applied")
        } catch {
            #expect(error.localizedDescription.contains("edits[0] found no match"))
        }
        do {
            _ = try await store.editArtifact(
                artifactID: docID,
                edits: [
                    .init(find: "Alpha", replace: "Omega"),
                    .init(find: "##", replace: "#"),
                ],
                append: nil,
                expectedRevision: newRevision
            )
            Issue.record("an ambiguous find was applied")
        } catch {
            #expect(error.localizedDescription.contains("edits[1] matches 3 places"))
        }
        let unchanged = try parseJSON(try await store.readArtifact(artifactID: docID))
        #expect(unchanged["revision"] as? String == newRevision)
        #expect((unchanged["markdown"] as? String)?.contains("Alpha, Beta and Gamma.") == true)

        // replace_all lifts the single-match rule on purpose.
        let headings = try parseJSON(try await store.editArtifact(
            artifactID: docID,
            edits: [.init(find: "## ", replace: "### ", replaceAll: true)],
            append: nil,
            expectedRevision: newRevision
        ))
        #expect(headings["replacements"] as? Int == 3)
        let reread = try parseJSON(try await store.readArtifact(artifactID: docID))
        #expect((reread["markdown"] as? String)?.contains("### Companies") == true)

        // No edits and no append is a caller mistake, not an empty success.
        do {
            _ = try await store.editArtifact(
                artifactID: docID,
                edits: [],
                append: nil,
                expectedRevision: try #require(headings["revision"] as? String)
            )
            Issue.record("an empty edit was accepted")
        } catch {
            #expect(error.localizedDescription.contains("at least one"))
        }
    }

    @Test("edit_doc lands on a Doc the learner is typing in, and refuses only an edit whose own passage changed")
    func mcpEditDocAppliesToTheNewerBody() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let created = try parseJSON(try await store.createArtifact(
            title: "Engineered human resilience",
            homeNotebookID: nil,
            notebookIDs: [],
            markdown: "# Resilience\n\n## Summary\n\nOld summary.\n\n## Mitochondria\n\nOld mitochondria.\n"
        ))
        let docID = try #require((created["doc"] as? [String: Any])?["id"] as? String)
        let read = try #require(created["revision"] as? String)

        // 2026-09-29: the learner drafts the next paragraph in the editor,
        // which saves as they type, while the chat rewrites the Summary from
        // the revision it read. The edit goes onto the newer body and the
        // learner's draft stays.
        let typed = try await store.notebookFileStorage.writeArtifactMarkdown(
            artifactID: docID,
            markdown: "# Resilience\n\n## Summary\n\nOld summary.\n\n## Mitochondria\n\nMy own draft of this.\n",
            expectedRevision: read
        )
        let edited = try parseJSON(try await store.editArtifact(
            artifactID: docID,
            edits: [.init(find: "Old summary.", replace: "New summary.")],
            append: nil,
            expectedRevision: read
        ))
        #expect(edited["replacements"] as? Int == 1)
        #expect(edited["doc_changed_meanwhile"] as? Bool == true)
        #expect((edited["doc_changed_guidance"] as? String)?.contains("read_doc") == true)
        let afterEdit = try parseJSON(try await store.readArtifact(artifactID: docID))
        #expect(afterEdit["markdown"] as? String
            == "# Resilience\n\n## Summary\n\nNew summary.\n\n## Mitochondria\n\nMy own draft of this.\n")
        #expect(afterEdit["revision"] as? String == edited["revision"] as? String)
        #expect(edited["revision"] as? String != typed.revision)

        // An edit of the passage the learner rewrote is refused, says why, and
        // changes nothing.
        do {
            _ = try await store.editArtifact(
                artifactID: docID,
                edits: [.init(find: "Old mitochondria.", replace: "Chat's mitochondria.")],
                append: nil,
                expectedRevision: read
            )
            Issue.record("an edit of a passage changed since it was read was applied")
        } catch {
            let message = error.localizedDescription
            #expect(message.contains("changed after you read it"))
            #expect(message.contains("edits[0] found no match"))
            #expect(!message.contains("Reload it"))
        }
        #expect(try parseJSON(try await store.readArtifact(artifactID: docID))["revision"] as? String
            == edited["revision"] as? String)

        // write_doc replaces the whole body, so a stale revision still refuses,
        // in words that point at edit_doc, and nothing is saved.
        do {
            _ = try await store.writeArtifact(artifactID: docID, markdown: "# Resilience\n\nGone.", expectedRevision: read)
            Issue.record("write_doc overwrote a newer body")
        } catch {
            let message = error.localizedDescription
            #expect(message.contains("Nothing was saved"))
            #expect(message.contains("edit_doc"))
        }
        #expect((try parseJSON(try await store.readArtifact(artifactID: docID))["markdown"] as? String)?
            .contains("My own draft of this.") == true)
    }

    @Test("MCP can archive and restore a Notebook without deleting its context")
    func mcpNotebookArchiveIsNonDestructive() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let dbPath = URL(fileURLWithPath: tmpPath).appendingPathComponent("knowledge.db").path
        try insertSource(
            dbPath: dbPath,
            id: "archive-source",
            title: "Context that must survive",
            content: "Preserved source content."
        )
        let knowledge = try store.knowledgeStore()
        let notebook = try knowledge.createCompanionGoal(
            title: "Archive me",
            topic: "archiving",
            startAt: Date(),
            endAt: LearningGoalRecord.openEndedEndAt,
            dailyTarget: 3,
            discoveryEnabled: false,
            seedSourceIDs: ["archive-source"]
        )

        _ = try await store.updateNotebook(
            notebookID: notebook.id,
            title: nil,
            description: nil,
            topic: nil,
            endDateString: nil,
            openEnded: nil,
            dailyTarget: nil,
            discover: nil,
            status: LearningGoalStatus.archived.rawValue
        )

        let archived = try #require(try knowledge.loadLearningGoal(notebook.id))
        #expect(archived.isArchived)
        #expect(archived.approvedSourceIDs == ["archive-source"])
        #expect(!((try store.listNotebooks(includeCompleted: false)).contains("Archive me")))
        let archivedListing = try parseJSON(try store.listNotebooks(includeCompleted: true))
        let archivedHeadlines = try #require(archivedListing["goals"] as? [[String: Any]])
        #expect(archivedHeadlines.contains {
            $0["id"] as? String == notebook.id && $0["status"] as? String == "archived"
        })

        _ = try await store.updateNotebook(
            notebookID: notebook.id,
            title: nil,
            description: nil,
            topic: nil,
            endDateString: nil,
            openEnded: nil,
            dailyTarget: nil,
            discover: nil,
            status: LearningGoalStatus.active.rawValue
        )

        let restored = try #require(try knowledge.loadLearningGoal(notebook.id))
        #expect(restored.lifecycleStatus == .active)
        #expect(restored.approvedSourceIDs == ["archive-source"])
        #expect((try store.listNotebooks(includeCompleted: false)).contains("Archive me"))
    }

    @Test("update_notebook summary sets, reports, and clears the card description")
    func updateNotebookSummary() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let knowledge = try store.knowledgeStore()
        let notebook = try knowledge.createCompanionGoal(
            title: "GDF15",
            description: "Cite the assay used.",
            topic: "GDF15",
            startAt: Date(),
            endAt: LearningGoalRecord.openEndedEndAt,
            dailyTarget: 3,
            discoveryEnabled: false,
            seedSourceIDs: []
        )

        _ = try await store.updateNotebook(
            notebookID: notebook.id,
            title: nil,
            description: nil,
            summary: "A stress hormone and its receptor",
            topic: nil,
            endDateString: nil,
            openEnded: nil,
            dailyTarget: nil,
            discover: nil
        )
        let updated = try #require(try knowledge.loadLearningGoal(notebook.id))
        #expect(updated.summary == "A stress hormone and its receptor")
        // Instructions are a different field and stay put.
        #expect(updated.description == "Cite the assay used.")

        let detail = try parseJSON(try store.getNotebookDetail(notebookID: notebook.id))
        #expect(detail["summary"] as? String == "A stress hormone and its receptor")
        #expect(detail["instructions"] as? String == "Cite the assay used.")

        // Omitted keeps it; "" clears it.
        _ = try await store.updateNotebook(
            notebookID: notebook.id,
            title: "GDF15 biology",
            description: nil,
            topic: nil,
            endDateString: nil,
            openEnded: nil,
            dailyTarget: nil,
            discover: nil
        )
        #expect(try #require(try knowledge.loadLearningGoal(notebook.id)).summary == "A stress hormone and its receptor")

        _ = try await store.updateNotebook(
            notebookID: notebook.id,
            title: nil,
            description: nil,
            summary: "",
            topic: nil,
            endDateString: nil,
            openEnded: nil,
            dailyTarget: nil,
            discover: nil
        )
        let cleared = try #require(try knowledge.loadLearningGoal(notebook.id))
        #expect(cleared.summary == nil)
        #expect(try parseJSON(try store.getNotebookDetail(notebookID: notebook.id))["summary"] == nil)
    }

    /// The Goals tab's Delete over MCP (product owner, 2026-09-19: "please give me a
    /// way to delete goals also"): the Goal goes, a Notebook is refused.
    @Test("delete_learning_goal removes a Goal, refuses a Notebook, and names a missing id")
    func deleteLearningGoalOverMCP() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { cleanup(tmpPath) }
        let knowledge = try store.knowledgeStore()
        let notebook = try knowledge.createCompanionGoal(
            title: "Pool", description: nil, topic: "pool",
            startAt: Date(), endAt: LearningGoalRecord.openEndedEndAt,
            dailyTarget: 3, discoveryEnabled: false, seedSourceIDs: [], parentNotebookID: nil
        )
        let goal = try knowledge.createCompanionGoal(
            title: "Understand the method", description: nil, topic: "method",
            startAt: Date(), endAt: Date().addingTimeInterval(7 * 86_400),
            dailyTarget: 3, discoveryEnabled: false, seedSourceIDs: [], parentNotebookID: notebook.id
        )

        let deleted = try parseJSON(try store.deleteLearningGoal(goalID: goal.id))
        #expect(deleted["status"] as? String == "deleted")
        #expect(deleted["goal_id"] as? String == goal.id)
        #expect(try knowledge.loadLearningGoal(goal.id) == nil)
        #expect(try knowledge.loadLearningGoal(notebook.id) != nil, "the Notebook it was tagged to stays")

        do {
            _ = try store.deleteLearningGoal(goalID: notebook.id)
            Issue.record("a Notebook went through")
        } catch let error as MCPError {
            #expect(error.localizedDescription.contains("delete_notebook"))
        }
        #expect(try knowledge.loadLearningGoal(notebook.id) != nil)
        do {
            _ = try store.deleteLearningGoal(goalID: goal.id)
            Issue.record("a deleted Goal went through")
        } catch let error as MCPError {
            #expect(error.localizedDescription.contains("list_goals"))
        }
    }
}

#endif

@Suite("Changing one part of a site file, and a site's versions")
struct SiteSourceEditTests {
    private let page = """
        <!doctype html>
        <html><head><style id="theme">.a > .b { color: red } /* <g id="dark"> */</style>
        <!-- <g id="dark">old</g> -->
        <script>if (a < b) { var s = "<g id='dark'></g>"; }</script></head>
        <body><figure id="cycle"><svg viewBox="0 0 10 10">
          <g id="triplet"><text>Triplet</text><g class="inner"><circle r="2"/></g></g>
          <g id="dark" data-recall="What is this?"><circle r="3" /><text>Dark state</text><g><path d="M0 0"/></g></g>
          <path id="arrow" d="M1 1 L 2 2"/>
        </svg></figure>
        <p id="open">No end
        </body></html>
        """

    @Test("An element is found by its id in the source as written: nested same-name tags, self-closing tags, and never inside a comment, a script or a style")
    func elementByID() throws {
        #expect(SiteSourceEdit.elementSource(id: "dark", in: page) == #"<g id="dark" data-recall="What is this?"><circle r="3" /><text>Dark state</text><g><path d="M0 0"/></g></g>"#)
        #expect(SiteSourceEdit.elementSource(id: "triplet", in: page) == #"<g id="triplet"><text>Triplet</text><g class="inner"><circle r="2"/></g></g>"#)
        #expect(SiteSourceEdit.elementSource(id: "arrow", in: page) == #"<path id="arrow" d="M1 1 L 2 2"/>"#)
        #expect(SiteSourceEdit.elementSource(id: "theme", in: page)?.hasSuffix("</style>") == true)
        #expect(SiteSourceEdit.elementSource(id: "cycle", in: page)?.hasSuffix("</svg></figure>") == true)
        #expect(throws: SiteSourceEdit.Failure.noElement("nucleus")) { try SiteSourceEdit.elementRange(id: "nucleus", in: page) }
        #expect(throws: SiteSourceEdit.Failure.unclosedElement("open")) { try SiteSourceEdit.elementRange(id: "open", in: page) }
        #expect(throws: SiteSourceEdit.Failure.severalElements("dark", 2)) {
            try SiteSourceEdit.elementRange(id: "dark", in: page + "<div id=\"dark\"></div>")
        }
        // Upper case, an unquoted id, a ">" inside an attribute, and data-id is not id.
        #expect(SiteSourceEdit.elementSource(id: "box", in: "<DIV ID=box class=a><div>in</div></DIV><p>after</p>") == "<DIV ID=box class=a><div>in</div></DIV>")
        let tricky = #"<a data-id="x" title="a > b" id="x">link</a>"#
        #expect(SiteSourceEdit.elementSource(id: "x", in: tricky) == tricky)
        #expect(SiteSourceEdit.elementSource(id: "b", in: "<g id=\"é\"><text>naïve — 😀</text></g><g id=\"b\">x</g>") == "<g id=\"b\">x</g>")
    }

    @Test("Edits apply in order, all or none, each to one place; a file with Windows line ends keeps them")
    func edits() throws {
        let applied = try SiteSourceEdit.apply([
            .init(target: .element(id: "dark"), replacement: #"<g id="dark"><circle r="6"/></g>"#),
            .init(target: .text("<text>Triplet</text>"), replacement: "<text>Triplet state</text>"),
        ], to: page)
        #expect(applied.text.contains(#"<g id="dark"><circle r="6"/></g>"#))
        #expect(applied.text.contains("<text>Triplet state</text>"))
        #expect(applied.text.contains("<!-- <g id=\"dark\">old</g> -->"))
        #expect(applied.changes.count == 2)
        #expect(throws: SiteSourceEdit.Failure.textAmbiguous("<circle", 2)) {
            try SiteSourceEdit.apply([.init(target: .text("<circle"), replacement: "x")], to: page)
        }
        #expect(throws: SiteSourceEdit.Failure.textNotFound("zebra")) {
            try SiteSourceEdit.apply([.init(target: .text("Triplet"), replacement: "T"), .init(target: .text("zebra"), replacement: "x")], to: page)
        }
        #expect(throws: SiteSourceEdit.Failure.emptyFind) { try SiteSourceEdit.apply([.init(target: .text(""), replacement: "x")], to: page) }
        #expect(throws: SiteSourceEdit.Failure.unchanged) {
            try SiteSourceEdit.apply([.init(target: .text("Triplet"), replacement: "Triplet")], to: page)
        }
        let windows = try SiteSourceEdit.apply(
            [.init(target: .text("<p>one</p>\n<p>two</p>"), replacement: "<p>1</p>\n<p>2</p>")],
            to: "<p>one</p>\r\n<p>two</p>\r\n"
        )
        #expect(windows.text == "<p>1</p>\r\n<p>2</p>\r\n")
    }

    @Test("A site keeps its newest versions: thirty at most, within its size, and always the newest")
    func versionPolicy() {
        let versions = (0..<40).map { index in
            SiteVersion(id: "\(index)-edit", savedAt: Date(timeIntervalSince1970: TimeInterval(index)), reason: .edit)
        }
        let small = Dictionary(uniqueKeysWithValues: versions.map { ($0.id, 1_000) })
        #expect(SiteVersionPolicy.versionsToDrop(versions, byteCounts: small).map(\.id) == (0..<10).reversed().map { "\($0)-edit" })
        // Sizes: the newest is kept whatever it weighs, then what fits.
        let heavy = Dictionary(uniqueKeysWithValues: versions.map { ($0.id, 100 * 1_024 * 1_024) })
        let dropped = SiteVersionPolicy.versionsToDrop(versions, byteCounts: heavy)
        #expect(dropped.count == 39)
        #expect(!dropped.contains { $0.id == "39-edit" })
        let name = SiteVersionPolicy.folderName(savedAt: Date(timeIntervalSince1970: 1_800_000_000.123), reason: .restore)
        #expect(name == "1800000000123-restore")
        #expect(SiteVersionPolicy.version(folderName: name)?.reason == .restore)
        #expect(SiteVersionPolicy.version(folderName: ".staging-abc") == nil)
        #expect(SiteVersionPolicy.version(folderName: "12-unknown") == nil)
    }

    @Test("The versions folder keeps a site's files and text copy, lists them newest first, and removes them with the site")
    func versionFolder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("site_versions_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let site = root.appendingPathComponent("live/Site", isDirectory: true)
        try FileManager.default.createDirectory(at: site.appendingPathComponent("css"), withIntermediateDirectories: true)
        try Data("<h1>one</h1>".utf8).write(to: site.appendingPathComponent("index.html"))
        try Data("h1{}".utf8).write(to: site.appendingPathComponent("css/site.css"))
        let copy = root.appendingPathComponent("live/document.md")
        try Data("one".utf8).write(to: copy)
        let history = SiteVersionHistory(rootDirectory: root.appendingPathComponent("SiteHistory", isDirectory: true))

        let moment = Date(timeIntervalSince1970: 1_800_000_000)
        let first = try #require(history.keep(siteDirectory: site, textCopy: copy, artifactID: "site-a", reason: .edit, at: moment))
        try Data("<h1>two</h1>".utf8).write(to: site.appendingPathComponent("index.html"))
        // The same millisecond takes the next free one.
        let second = try #require(history.keep(siteDirectory: site, textCopy: copy, artifactID: "site-a", reason: .restore, at: moment))
        #expect(history.versions(of: "site-a").map(\.id) == [second.id, first.id])
        let files = try history.files(of: first, artifactID: "site-a")
        #expect(files.map(\.path) == ["css/site.css", "index.html"])
        #expect(files.last.map { String(decoding: $0.data, as: UTF8.self) } == "<h1>one</h1>")
        #expect(history.textCopy(of: first, artifactID: "site-a") == "one")
        #expect(history.byteCounts(of: [first], artifactID: "site-a")[first.id] ?? 0 > 0)
        #expect(history.versions(of: "site-b").isEmpty)
        #expect(history.keep(siteDirectory: site, textCopy: nil, artifactID: "../escape", reason: .edit) == nil)
        history.removeHistory(of: "site-a")
        #expect(history.versions(of: "site-a").isEmpty)
    }
}

/// One slide shows one thing (product owner, 2026-12-29): every save of a slide
/// answers with the rule, and names what looks like several slides in one.
struct SlideCheckTests {
    static let tabbed = """
    <section id="s" data-canvas="Muscle"><nav role="tablist"><button role="tab" aria-selected="true">Analogy</button>\
    <button role="tab">Measurements</button></nav><svg></svg></section>
    """

    @Test("Tabs, named parts, steps and Next and Back are found", arguments: [
        (SlideCheckTests.tabbed, "tabs"),
        (#"<button data-to="part-claim" aria-current="step">Claim</button><button data-to="part-test">Test</button>"#, "numbered steps"),
        (#"<button aria-controls="n-1">Tumor samples</button><button aria-controls="n-2">Model</button>"#, "buttons that open different parts"),
        (#"<button onclick="showStep(1)">1</button><button onclick="showStep(2)">2</button>"#, "buttons that open different parts"),
        (#"button.setAttribute('role', 'tab')"#, "tabs"),
        (#"<button>‹ Back</button><button id="n">Next ›</button>"#, "Next and Back"),
    ])
    func finds(_ text: String, _ sign: String) {
        #expect(SlideCheck.signs(in: text).contains(sign))
    }

    @Test("Interaction that brings one picture to life passes", arguments: [
        #"<input type="range" min="0" max="9"><button aria-pressed="false">Play</button>"#,
        #"<button aria-pressed="true">With the drug</button><table role="table"></table>"#,
        #"<button aria-haspopup="dialog" aria-controls="sources">Sources</button>"#,
        #"<button data-to="aging-theory-1">Open the slide under this one</button>"#,
        #"<g id="cell" onclick="grow()"></g><p>Next to the nucleus</p>"#,
    ])
    func passes(_ text: String) {
        #expect(SlideCheck.signs(in: text).isEmpty)
    }

    @Test("Only what a save wrote is looked at, and only beside a slide")
    func scope() {
        let slide = (path: "a.html", text: Self.tabbed)
        #expect(SlideCheck.findings(files: [slide], written: ["a.html"]) == [SlideCheck.Finding(path: "a.html", signs: ["tabs"])])
        #expect(SlideCheck.findings(files: [slide], written: ["style.css"]) == nil)
        #expect(SlideCheck.findings(files: [("page.html", "<nav role=\"tablist\"></nav>")], written: ["page.html"]) == nil)
    }

    @Test("A slide saved with tabs is kept, and the answer says so and gives the rule; reading it gives the rule too")
    func savedSlide() async throws {
        let (store, tmpPath) = try TestStores.mcp()
        defer { try? FileManager.default.removeItem(atPath: tmpPath) }
        func parsed(_ text: String) throws -> [String: Any] {
            try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        }
        let saved = try parsed(try await store.saveSite(
            site: nil, title: "Deck", html: "<html><body>\(Self.tabbed)</body></html>", files: nil,
            repository: nil, repositoryPath: nil, ref: nil, removeFiles: [], replaceAll: false,
            homeNotebookID: nil, notebookIDs: [], readRepository: nil
        ))
        #expect(saved["slide_rule"] as? String == Prompts.oneSlideRule)
        #expect((saved["slide_check"] as? [[String: Any]])?.first?["found"] as? String == "tabs")
        #expect((saved["message"] as? String)?.contains("several slides in one") == true)
        let site = try #require(saved["site_id"] as? String)
        #expect(try parsed(try await store.readSiteFile(site: site, path: "index.html"))["slide_rule"] as? String == Prompts.oneSlideRule)
        let edited = try parsed(try await store.editSiteFile(site: site, path: nil, edits: [
            ["find": Self.tabbed, "replace": "<section id=\"s\" data-canvas=\"Muscle\"><svg></svg></section>"],
        ]))
        #expect(edited["slide_rule"] != nil)
        #expect(edited["slide_check"] == nil)
    }

    @Test("Every tool that makes or changes a slide states the rule")
    func toolTexts() throws {
        let tools = Dictionary(MCPToolRegistry().tools.map { ($0.name, $0.description) }, uniquingKeysWith: { first, _ in first })
        for name in ["save_slides", "edit_slide", "edit_site_file", "replace_site_text", "save_animation", "edit_card_story"] {
            #expect(try #require(tools[name]).contains(Prompts.oneSlideRule), "\(name)")
        }
        #expect(Prompts.mcpServerInstructions.contains(Prompts.oneSlideRule))
    }
}
