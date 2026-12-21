import Foundation

// The source list normally hides archived chapters. A book repair needs to
// see those too, including two imports that used to share a single group.
extension KnowledgeStore {
    struct EditableBook: Equatable {
        struct Chapter: Equatable {
            let id: String
            let title: String
            let archived: Bool
            let hidden: Bool
            let wordCount: Int?
            let added: Double?
            let path: String?
            let url: String?
            let pages: Range<Int>?
            let hasText: Bool
        }

        let id: String
        let title: String
        let author: String?
        let subtitle: String?
        let edition: String?
        let kind: String?
        let coverPath: String?
        var chapters: [Chapter] = []
    }

    /// One snapshot, in reading order. The raw stored paths are used only to
    /// find the book's own files and never returned to the client.
    func editableBooks(id: String? = nil) throws -> [EditableBook] {
        let excluded = try knowledgeSearchExcludedSourceIDs()
        var books: [EditableBook] = []
        var unavailable = Set<String>()
        let predicate = id == nil ? "" : "AND b.id = ?"
        try queryBind("""
            SELECT b.id, b.title, b.author, b.subtitle, b.edition, b.kind, b.cover_path,
                   sp.id, sp.title, sp.status, sp.is_hidden, sp.word_count, sp.date_added,
                   sp.local_file_path, sp.url, sp.book_page_start, sp.book_page_count,
                   CASE WHEN sp.status = 'archived' THEN EXISTS(SELECT 1 FROM source_content sc WHERE sc.source_id = sp.id AND sc.content <> '') END,
                   s.team_id
            FROM books b
            JOIN group_members gm ON gm.group_id = b.id
            JOIN sources s ON s.id = gm.source_id
            JOIN source_projection sp ON sp.id = s.id
            WHERE sp.source_type = 'book' \(predicate)
            ORDER BY b.title COLLATE NOCASE, b.id, gm.sort_index IS NULL, gm.sort_index, sp.title, sp.id
            """, bind: { stmt in
                if let id { bind(stmt, 1, id) }
            }) { stmt in
                guard let bookID = string(stmt, 0), let title = string(stmt, 1),
                      let sourceID = string(stmt, 7), let chapterTitle = string(stmt, 8) else { return }
                // Never offer a partial book for a whole-book write.
                guard !excluded.contains(sourceID), string(stmt, 18) == nil else {
                    unavailable.insert(bookID)
                    return
                }
                if books.last?.id != bookID {
                    books.append(EditableBook(id: bookID, title: title, author: string(stmt, 2),
                        subtitle: string(stmt, 3), edition: string(stmt, 4), kind: string(stmt, 5),
                        coverPath: string(stmt, 6)))
                }
                var pages: Range<Int>?
                if let start = optionalInt(stmt, 15), let count = optionalInt(stmt, 16),
                   start >= 0, count > 0, start <= Int.max - count {
                    pages = start..<(start + count)
                }
                books[books.count - 1].chapters.append(.init(
                    id: sourceID, title: chapterTitle, archived: string(stmt, 9) == "archived",
                    hidden: optionalInt(stmt, 10) == 1, wordCount: optionalInt(stmt, 11),
                    added: optionalDouble(stmt, 12), path: string(stmt, 13), url: string(stmt, 14),
                    pages: pages, hasText: optionalInt(stmt, 17) == 1))
            }
        return books.filter { !unavailable.contains($0.id) }
    }

    /// The caller has already read any files. Check the snapshot again under
    /// the write lock so an intervening sync cannot move a different edition
    /// or lose another edit. The normal outbox triggers track each row.
    func editBook(
        original: EditableBook, metadata: CloudKitBookPayload, selected: Set<String>,
        restore: Bool, hidden: Bool?, recoveredText: [String: String]
    ) throws -> EditableBook {
        try exec("BEGIN IMMEDIATE")
        do {
            guard try editableBooks(id: original.id).first == original else {
                throw MCPError.invalidInput("The book changed. Read list_books again before editing it.")
            }
            let splitting = metadata.id != original.id
            if splitting || metadata.title != original.title || metadata.author != original.author
                || metadata.subtitle != original.subtitle || metadata.edition != original.edition
                || metadata.kind != original.kind || metadata.coverPath != original.coverPath {
                try saveBookRecord(metadata)
            }
            for chapter in original.chapters where selected.contains(chapter.id) {
                if splitting {
                    try execBind("UPDATE group_members SET group_id = ? WHERE group_id = ? AND source_id = ?") { stmt in
                        bind(stmt, 1, metadata.id)
                        bind(stmt, 2, original.id)
                        bind(stmt, 3, chapter.id)
                    }
                }
                if restore && chapter.archived {
                    if let url = chapter.url, !url.isEmpty { try undismissSource(url: url) }
                    if let text = recoveredText[chapter.id] {
                        try writeSourceContent(sourceID: chapter.id, content: text)
                        try writeStoredWordCount(sourceID: chapter.id, text: text)
                        try execBind("UPDATE sources SET state = ? WHERE id = ?") { stmt in
                            bind(stmt, 1, StudioArticleState.ready.rawValue)
                            bind(stmt, 2, chapter.id)
                        }
                    }
                    try unarchiveSource(chapter.id)
                }
                if let hidden, hidden != chapter.hidden, !chapter.archived || restore {
                    try setSourceHidden(chapter.id, hidden: hidden)
                }
            }
            if metadata.title != original.title {
                try renameBookChapterPrefixes(groupID: metadata.id, from: original.title, to: metadata.title)
            }
            guard let result = try editableBooks(id: metadata.id).first,
                  Set(result.chapters.map(\.id)) == selected else {
                throw MCPError.database("Could not verify the edited book's chapters.")
            }
            try exec("COMMIT")
            noteStoreChanged()
            return result
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }
}

extension MCPDataStore {
    private func bookJSON(_ book: KnowledgeStore.EditableBook, details: Bool) -> [String: Any] {
        let active = book.chapters.filter { !$0.archived }
        let hidden = active.filter(\.hidden).count
        var result: [String: Any] = [
            "book_id": book.id, "title": book.title, "author": book.author as Any,
            "subtitle": book.subtitle as Any, "edition": book.edition as Any, "kind": book.kind as Any,
            "has_cover": book.coverPath?.isEmpty == false,
            "visible_count": active.count - hidden, "hidden_count": hidden,
            "archived_count": book.chapters.count - active.count,
            "is_hidden": !active.isEmpty && active.count == hidden,
        ]
        if details {
            result["chapters"] = book.chapters.map { chapter -> [String: Any] in
                [
                    "source_id": chapter.id, "title": chapter.title,
                    "archived": chapter.archived, "hidden": chapter.hidden,
                    "word_count": chapter.wordCount as Any,
                    "added_at": chapter.added.map(appleToISO) as Any,
                ]
            }
        }
        return result
    }

    func listBooks(arguments: [String: Any]) throws -> String {
        let store = try knowledgeStore()
        let text = (arguments["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let id = arguments["book_id"] as? String
        let sourceID = arguments["source_id"] as? String
        let details = id != nil || sourceID != nil || (arguments["include_chapters"] as? Bool == true)
        let books = try store.editableBooks(id: id).filter { book in
            if let sourceID, !book.chapters.contains(where: { $0.id == sourceID }) { return false }
            if text.isEmpty { return true }
            func matches(_ value: String?) -> Bool {
                value?.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
            return [book.title, book.subtitle, book.author, book.edition, book.kind].contains(where: matches)
                || book.chapters.contains { matches($0.title) }
        }
        let offset = max(0, try Self.intArgument(arguments, "offset") ?? 0)
        let limit = min(100, max(1, try Self.intArgument(arguments, "limit") ?? 30))
        let page = books.dropFirst(offset).prefix(limit)
        var result: [String: Any] = ["total": books.count, "books": page.map { bookJSON($0, details: details) }]
        if page.endIndex < books.count { result["next_offset"] = page.endIndex }
        return try jsonString(result)
    }

    /// A client may choose a chapter, never a path on this Mac. Only the
    /// cover in that book's own import folder can become its thumbnail.
    private func originalBookCover(_ chapter: KnowledgeStore.EditableBook.Chapter) throws -> String {
        let root = sourceContentRoot.appendingPathComponent("Books", isDirectory: true)
        if let path = chapter.path {
            let absolute = path.hasPrefix("/") ? path : sourceContentRoot.appendingPathComponent(path).path
            if let folder = BookFilePlacement.bookFolder(ofFileAt: absolute, booksDir: root.path) {
                let cover = URL(fileURLWithPath: folder).appendingPathComponent("cover.jpg")
                let resolved = cover.resolvingSymlinksInPath()
                let expected = root.resolvingSymlinksInPath()
                    .appendingPathComponent(URL(fileURLWithPath: folder).lastPathComponent)
                    .appendingPathComponent("cover.jpg")
                if resolved.path == expected.path,
                   (try? resolved.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                   CloudKitRecordMapper.bookCoverJPEG(absolutePath: resolved.path) != nil,
                   let relative = relativeSourceContentPath(cover) {
                    return relative
                }
            }
        }
        throw MCPError.notFound("No imported cover is available on this Mac for that chapter.")
    }

    func updateBook(arguments: [String: Any]) throws -> String {
        let stringKeys: Set<String> = ["book_id", "title", "subtitle", "author", "edition", "kind", "cover_source_id", "cover_image_id"]
        let flags: Set<String> = ["hidden", "restore_archived"]
        for (key, value) in arguments {
            if stringKeys.contains(key), value is String { continue }
            if flags.contains(key), let number = value as? NSNumber,
               CFGetTypeID(number) == CFBooleanGetTypeID() { continue }
            if key == "split_source_ids", value is [String] { continue }
            throw MCPError.invalidInput("Unknown or invalid update_book field: \(key).")
        }
        func field(_ key: String, keeping old: String? = nil) -> String? {
            guard let value = arguments[key] as? String else { return old }
            return Self.nilIfBlank(value)
        }
        guard let id = field("book_id") else { throw MCPError.invalidInput("Pass book_id from list_books.") }
        let store = try knowledgeStore()
        guard let book = try store.editableBooks(id: id).first else {
            throw MCPError.notFound("No editable book with that ID in My Library. Use list_books.")
        }
        let split = arguments["split_source_ids"] as? [String]
        let allIDs = Set(book.chapters.map(\.id))
        let selected = split.map { Set($0) } ?? allIDs
        if let split {
            guard !selected.isEmpty, selected.count == split.count, selected.isStrictSubset(of: allIDs),
                  !selected.contains(id) else {
                throw MCPError.invalidInput("Split distinct chapters of this book only. Leave at least one chapter and the original whole-book source in place.")
            }
        }
        let previous = split == nil ? book : nil
        guard let title = field("title", keeping: previous?.title) else {
            throw MCPError.invalidInput("A title cannot be empty. Supply the new book's title when splitting.")
        }
        try Self.requirePlausibleSourceAuthor(field("author"))
        guard arguments["cover_source_id"] == nil || arguments["cover_image_id"] == nil else {
            throw MCPError.invalidInput("Choose cover_source_id or cover_image_id, not both.")
        }
        var coverPath = previous?.coverPath
        if arguments["cover_source_id"] != nil {
            coverPath = nil
            if let sourceID = field("cover_source_id") {
                guard selected.contains(sourceID), let chapter = book.chapters.first(where: { $0.id == sourceID }) else {
                    throw MCPError.invalidInput("Choose a cover_source_id from the chapters being edited.")
                }
                coverPath = try originalBookCover(chapter)
            }
        }
        if arguments["cover_image_id"] != nil {
            coverPath = nil
            if let imageID = field("cover_image_id")?.lowercased() {
                guard let group = GeneratedImageStore.group(containing: imageID) else {
                    throw MCPError.notFound("Choose an image from list_images.")
                }
                let image = imageID == group.imageID ? group.latest : group.shown(for: imageID)
                guard let jpeg = CloudKitRecordMapper.bookCoverJPEG(absolutePath: image.path) else {
                    throw MCPError.invalidInput("This Mac could not read the cover image.")
                }
                // Keep a thumbnail independent of later edits to the picture.
                coverPath = try KnowledgeStore.$installedSourceFileRootOverride.withValue(sourceContentRoot) {
                    try BookCovers.install(jpeg, hash: SyncIdentity.sha256Hex(jpeg))
                }
            }
        }
        let metadata = CloudKitBookPayload(
            id: previous?.id ?? UUID().uuidString.lowercased(), title: title,
            subtitle: field("subtitle", keeping: previous?.subtitle), author: field("author", keeping: previous?.author),
            edition: field("edition", keeping: previous?.edition), coverPath: coverPath,
            kind: field("kind", keeping: previous?.kind))
        let restore = arguments["restore_archived"] as? Bool == true
        let hidden = arguments["hidden"] as? Bool
        let chapters = book.chapters.filter { selected.contains($0.id) }
        guard restore || hidden != nil || !stringKeys.subtracting(["book_id"]).isDisjoint(with: arguments.keys) else {
            throw MCPError.invalidInput("Specify a book detail, hidden, or restore_archived true.")
        }
        if hidden != nil && !restore && chapters.allSatisfy(\.archived) {
            throw MCPError.invalidInput("All selected chapters are archived. Use restore_archived true to put them back.")
        }
        var recoveredText: [String: String] = [:]
        let restored = chapters.filter { restore && $0.archived }
        for chapter in restored where !chapter.hasText {
            guard let path = chapter.path ?? chapter.url else { continue }
            if let text = Self.extractTextFromLocalFile(path, pages: chapter.pages), !text.isEmpty {
                recoveredText[chapter.id] = text
            }
        }
        let saved = try store.editBook(original: book, metadata: metadata, selected: selected,
                                       restore: restore, hidden: hidden, recoveredText: recoveredText)
        var result = bookJSON(saved, details: true)
        result["restored_source_ids"] = restored.map(\.id)
        result["restored_without_text"] = restored.filter { !$0.hasText && recoveredText[$0.id] == nil }.map(\.id)
        if split != nil { result["split_from_book_id"] = id }
        return try jsonString(result)
    }
}
