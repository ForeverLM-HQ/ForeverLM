#if DEBUG && os(macOS)
  import Foundation
  import Testing
  @testable import ForeverLM

  @Suite("Learning Lab read-only library access")
  struct LearningLabLibraryTests {
    @Test("A missing production library is never created by the lab")
    func absentLibrary() async throws {
      let support = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try FileManager.default.createDirectory(
        at: support.appendingPathComponent("ForeverLM/.appdata"), withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: support) }
      let lab = LearningLabLibrary(support: support)
      await #expect(throws: SQLiteConnectionError.self) {
        _ = try await lab.search("", offset: 0, withFigures: false)
      }
      #expect(
        !FileManager.default.fileExists(
          atPath: support.appendingPathComponent("ForeverLM/.appdata/knowledge.db").path))
    }

    @Test(
      "Search includes archived records, scopes by notebook, reads pages, and writes drafts apart")
    func readAndPractice() async throws {
      let support = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      let directory = support.appendingPathComponent("ForeverLM/.appdata")
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: support) }
      let file = directory.appendingPathComponent("knowledge.db")
      let connection = try SQLiteHandle(path: file.path)
      try connection.executeScript(
        """
        CREATE TABLE sources(id TEXT PRIMARY KEY,title TEXT,source_type TEXT,status TEXT,date_added INT,url TEXT,local_file_path TEXT);
        CREATE VIEW source_projection AS SELECT * FROM sources;
        CREATE TABLE source_content(source_id TEXT PRIMARY KEY,content TEXT);
        CREATE TABLE paper_figures(figure_id TEXT,source_id TEXT,figure_label TEXT,page_index INT,caption TEXT,analysis_json TEXT);
        CREATE TABLE paper_figure_index_state(source_id TEXT,pdf_path TEXT);
        CREATE TABLE learning_goals(id TEXT,title TEXT,entity_kind TEXT);
        CREATE TABLE learning_goal_items(goal_id TEXT,source_id TEXT);
        INSERT INTO sources VALUES('a','Coastal water','paper','active',2,'https://example.org/a',null),
                                  ('b','Coastal winds','article','archived',1,'https://example.org/b',null);
        INSERT INTO learning_goals VALUES('n','Coast','notebook');
        INSERT INTO learning_goal_items VALUES('n','b');
        INSERT INTO paper_figures VALUES('f','a','Figure 1',0,'Water level',null);
        """)
      try connection.execute(
        "INSERT INTO source_content VALUES('a',?)",
        [.text(String(repeating: "é", count: 8000) + "Ending")])
      let version = try connection.scalarInteger("PRAGMA data_version")
      let lab = LearningLabLibrary(support: support)
      let library = try await lab.search("coastal", offset: 0, withFigures: false)
      #expect(library.sources.map(\.id) == ["a", "b"])
      let within = try await lab.search("", offset: 0, withFigures: false, notebook: "n")
      #expect(within.sources.map(\.status) == ["archived"])
      let figures = try await lab.search("", offset: 0, withFigures: true)
      #expect(figures.sources.map(\.id) == ["a"])
      let text = try await lab.passage(source: "a", offset: 8000)
      #expect(text.text == "Ending")
      #expect(text.figures.map(\.id) == ["f"])
      await #expect(throws: LearningLabLibrary.Failure.self) {
        _ = try await lab.picture(source: "b", figureID: "f", pageIndex: 0)
      }
      let attempt = #"{"written":"A gentle rise"}"#
      _ = try await lab.request(
        "save", id: "predict", figureID: "", query: "", offset: 0, figures: false, value: attempt)
      let reopened = LearningLabLibrary(support: support)
      let draft = try await reopened.request(
        "load", id: "predict", figureID: "", query: "", offset: 0, figures: false, value: "")
      #expect(draft == attempt)
      #expect(try connection.scalarInteger("PRAGMA data_version") == version)
      #expect(
        try connection.scalarInteger("SELECT count(*) FROM sqlite_master WHERE name='attempts'")
          == 0)
    }
  }
#endif
