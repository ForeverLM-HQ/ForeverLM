#if os(macOS)
  import Foundation
  import PDFKit
  import SQLite3

  /// The production file is opened read-only, without KnowledgeStore's launch, migrations or sync.
  actor LearningLabLibrary {
    struct Source: Codable {
      let id, title, kind, status: String
      let figures: Int64
    }
    struct Search: Codable {
      let sources: [Source]
      let count: Int64
    }
    struct Figure: Codable {
      let id, label, caption: String
      let page: Int64
    }
    struct Passage: Codable {
      let text: String
      let length: Int64
      let figures: [Figure]
      let hasPDF, archived: Bool
    }
    struct Picture: Codable {
      let image: String
      let text: String?
      let page, pages: Int
      let cropped: Bool
    }

    enum Failure: String, LocalizedError {
      case source = "This source is no longer in the library."
      case figure = "This figure is no longer in the source."
      case pdf = "The source PDF is unavailable on this Mac."
      case page = "This page could not be rendered."
      case request = "The Learning Lab request is invalid."
      var errorDescription: String? { rawValue }
    }

    private var draftConnection: SQLiteHandle?
    private let root: URL
    private let teamID: String?
    private let draftScope: String
    init(
      root: URL = ForeverLMRuntimeIdentity.applicationSupportRootURL,
      teamID: String? = nil, draftScope: String = ""
    ) {
      self.root = root
      self.teamID = teamID
      self.draftScope = draftScope
    }

    private func withLibrary<T>(_ body: (OpaquePointer) throws -> T) throws -> T {
      let file = root.appendingPathComponent(".appdata/knowledge.db")
      var handle: OpaquePointer?
      guard
        sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil)
          == SQLITE_OK,
        let db = handle
      else {
        let message = SQLiteStatements.message(handle)
        sqlite3_close(handle)
        throw SQLiteConnectionError.openFailed(path: file.path, message: message)
      }
      defer { sqlite3_close(db) }
      sqlite3_busy_timeout(db, 1500)
      return try body(db)
    }

    func notebooks() throws -> [[String: String]] {
      try withLibrary { db in
        var result: [[String: String]] = []
        try SQLiteStatements.run(
          db,
          "SELECT id,title FROM learning_goals WHERE entity_kind=? AND team_id IS ? ORDER BY title COLLATE NOCASE,id",
          [.text(LearningGoalEntityKind.notebook), teamID.map(SQLiteValue.text) ?? .null]
        ) { row in
          if let id = row.text(0), let title = row.text(1) {
            result.append(["id": id, "title": title])
          }
        }
        return result
      }
    }

    func search(_ query: String, offset: Int, withFigures: Bool, notebook: String = "") throws
      -> Search
    {
      let limit = 30
      let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
      return try withLibrary { db in
        let predicate = """
          FROM source_projection p
          WHERE p.team_id IS ? AND (? = '' OR instr(lower(coalesce(nullif(p.title,''),p.url,'')),lower(?)) > 0)
          \(notebook.isEmpty ? "" : "AND p.id IN (SELECT source_id FROM learning_goal_items WHERE goal_id=?)")
          \(withFigures ? "AND EXISTS (SELECT 1 FROM paper_figures f WHERE f.source_id=p.id)" : "")
          """
        let args: [SQLiteValue] =
          [teamID.map(SQLiteValue.text) ?? .null, .text(needle), .text(needle)] + (notebook.isEmpty ? [] : [.text(notebook)])
        var count: Int64 = 0
        try SQLiteStatements.run(db, "SELECT count(*) " + predicate, args) {
          count = $0.integer(0) ?? 0
        }
        var sources: [Source] = []
        let columns = """
          SELECT p.id,coalesce(nullif(p.title,''),nullif(p.url,''),p.id),p.source_type,p.status,
                 (SELECT count(*) FROM paper_figures f WHERE f.source_id=p.id)
          """
        try SQLiteStatements.run(
          db, columns + " " + predicate + " ORDER BY p.date_added DESC,p.id LIMIT ? OFFSET ?",
          args + [.integer(Int64(limit)), .integer(Int64(max(0, offset)))]
        ) { row in
          guard let id = row.text(0), let title = row.text(1), let kind = row.text(2),
            let status = row.text(3),
            let figures = row.integer(4)
          else { throw Failure.source }
          sources.append(Source(id: id, title: title, kind: kind, status: status, figures: figures))
        }
        return Search(sources: sources, count: count)
      }
    }

    func passage(source: String, offset: Int) throws -> Passage {
      try withLibrary { db in
        var text: String?
        var length: Int64?
        var pdf = false
        var archived = false
        try SQLiteStatements.run(
          db,
          """
          SELECT substr(c.content,?,8000), length(c.content), coalesce(i.pdf_path,p.local_file_path,p.url), p.status
          FROM source_projection p LEFT JOIN source_content c ON c.source_id=p.id
          LEFT JOIN paper_figure_index_state i ON i.source_id=p.id WHERE p.id=? AND p.team_id IS ?
          """, [.integer(Int64(max(0, offset)) + 1), .text(source), teamID.map(SQLiteValue.text) ?? .null]
        ) { row in
          archived = row.text(3) == "archived"
          text = row.text(0) ?? ""
          length = row.integer(1) ?? 0
          pdf = row.text(2).map { ($0 as NSString).pathExtension.lowercased() == "pdf" } ?? false
        }
        guard let text, let length else { throw Failure.source }
        var figures: [Figure] = []
        try SQLiteStatements.run(
          db,
          """
          SELECT figure_id,figure_label,caption,page_index FROM paper_figures WHERE source_id=?
          ORDER BY page_index,figure_label COLLATE NOCASE
          """, [.text(source)]
        ) { row in
          guard let id = row.text(0), let label = row.text(1), let caption = row.text(2),
            let page = row.integer(3)
          else { throw Failure.figure }
          figures.append(Figure(id: id, label: label, caption: caption, page: page))
        }
        return Passage(
          text: text, length: length, figures: figures, hasPDF: pdf || !figures.isEmpty, archived: archived)
      }
    }

    func picture(source: String, figureID: String, pageIndex: Int) throws -> Picture {
      var paths: [String] = []
      var index = pageIndex
      var crop: PaperFigureRect?
      try withLibrary { db in
        try SQLiteStatements.run(
          db,
          """
          SELECT i.pdf_path,p.local_file_path,p.url FROM source_projection p
          LEFT JOIN paper_figure_index_state i ON i.source_id=p.id WHERE p.id=? AND p.team_id IS ?
          """, [.text(source), teamID.map(SQLiteValue.text) ?? .null]
        ) { row in paths = [row.text(0), row.text(1), row.text(2)].compactMap { $0 } }
        if !figureID.isEmpty {
          var found = false
          try SQLiteStatements.run(
            db,
            "SELECT page_index,analysis_json FROM paper_figures WHERE figure_id=? AND source_id=?",
            [.text(figureID), .text(source)]
          ) { row in
            guard let page = row.integer(0) else { throw Failure.figure }
            found = true
            index = Int(page)
            if let data = row.text(1)?.data(using: .utf8) {
              crop = (try? JSONDecoder().decode(PaperFigureAnalysis.self, from: data))?.figureRect
            }
          }
          guard found else { throw Failure.figure }
        }
      }
      let content = root.appendingPathComponent("Content")
      let legacy = URL(fileURLWithPath: StorageService.ubiquityContentRootPath)
      for rawPath in paths where !rawPath.isEmpty {
        if let scheme = URL(string: rawPath)?.scheme, scheme != "file" { continue }
        let rawFile = URL(string: rawPath)?.isFileURL == true ? URL(string: rawPath)?.path : rawPath
        guard let rawFile, (rawFile as NSString).pathExtension.lowercased() == "pdf" else {
          continue
        }
        let relative = StorageService.relativeSourcePath(rawFile)
        let candidates = relative.hasPrefix("/")
          ? [URL(fileURLWithPath: relative)]
          : [content, legacy].map { $0.appendingPathComponent(relative) }
        guard let document = candidates.lazy.compactMap({ PDFDocument(url: $0) }).first else { continue }
        guard (0..<document.pageCount).contains(index), let page = document.page(at: index),
          let rendered = SourceImageCatalog.renderPage(page, crop: crop, maxPixelSize: 1250)
        else { throw Failure.page }
        return Picture(
          image: "data:\(rendered.mediaType);base64,\(rendered.data.base64EncodedString())",
          text: page.string, page: index, pages: document.pageCount, cropped: crop?.isValid == true)
      }
      throw Failure.pdf
    }

    // Working drafts are private to this profile. Save as Page publishes only on request.
    private func drafts() throws -> SQLiteHandle {
      if let draftConnection { return draftConnection }
      let directory = root.appendingPathComponent("Learning Lab")
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let db = try SQLiteHandle(path: directory.appendingPathComponent("attempts.sqlite").path)
      try db.execute(
        "CREATE TABLE IF NOT EXISTS attempts (exercise TEXT PRIMARY KEY, body TEXT NOT NULL)")
      draftConnection = db
      return db
    }

    func request(
      _ operation: String, id: String, figureID: String, query: String, offset: Int,
      figures: Bool, value: String
    ) throws -> String {
      let encoder = JSONEncoder()
      func json<T: Encodable>(_ object: T) throws -> String {
        String(decoding: try encoder.encode(object), as: UTF8.self)
      }
      switch operation {
      case "notebooks": return try json(notebooks())
      case "search":
        return try json(search(query, offset: offset, withFigures: figures, notebook: id))
      case "passage": return try json(passage(source: id, offset: offset))
      case "picture": return try json(picture(source: id, figureID: figureID, pageIndex: offset))
      case "load", "save":
        guard ["predict", "rebuild", "compare", "transfer", "model"].contains(id) else {
          throw Failure.request
        }
        let key = draftScope.isEmpty ? id : draftScope + "/" + id
        let db = try drafts()
        if operation == "load" {
          return try db.scalarText("SELECT body FROM attempts WHERE exercise=?", [.text(key)])
            ?? "null"
        }
        guard value.utf8.count <= 1_000_000 else { throw Failure.request }
        try db.execute(
          "INSERT INTO attempts(exercise,body) VALUES(?,?) ON CONFLICT(exercise) DO UPDATE SET body=excluded.body",
          [.text(key), .text(value)])
        return "true"
      default: throw Failure.request
      }
    }
  }
#endif
