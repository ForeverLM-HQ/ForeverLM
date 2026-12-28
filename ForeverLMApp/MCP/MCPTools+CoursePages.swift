import Foundation

/// A course whose lectures are pages (docs-site/courses.md, "Courses without videos"): one site in
/// the library holds every lecture's page, and its `course.json` lists them with the text and the
/// quiz of each. Filling the course from it makes or refreshes all of them in one call, so a course
/// of a hundred lectures is written once, in the site, and never travels through the calls.
extension MCPDataStore {
    /// `course.json`, beside the site's `index.html`.
    struct CoursePages: Decodable {
        struct Lecture: Decodable {
            let number: Int
            let title: String
            /// The place the page opens at: what follows the site's address (`#I-7`).
            let page: String
            /// The site's file with the lecture as text, which chat, voice and review read. A site holds
            /// 200 files at most, so many lectures can share a JSON file: `lessons/1.json#I-7` is the
            /// entry `I-7` of that file. `quiz` works the same way.
            let text: String
            /// The site's file with the lecture's practice quiz, `learning_points` and `questions` as
            /// save_course_quiz takes them; the lecture itself is every question's source.
            let quiz: String?
        }

        static let fileName = "course.json"
        let lectures: [Lecture]
    }

    func fillCourse(courseID input: String, fromPagesOf site: String) async throws -> String {
        let artifact = try await librarySite(site)
        func file(_ path: String) async throws -> Data {
            guard let data = try await notebookFileStorage.readLocalSiteFile(artifactID: artifact.id, path: path) else {
                throw MCPError.invalidInput("‘\(artifact.title)’ has no file \(path).")
            }
            return data
        }
        var bundles: [String: [String: Any]] = [:]
        /// The file at a path, or one entry of a JSON file when the path ends in `#entry`.
        func content(_ path: String) async throws -> Any {
            let parts = path.split(separator: "#", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return try await file(path) }
            if bundles[parts[0]] == nil {
                bundles[parts[0]] = try JSONSerialization.jsonObject(with: await file(parts[0])) as? [String: Any]
            }
            guard let entry = bundles[parts[0]]?[parts[1]] else {
                throw MCPError.invalidInput("‘\(artifact.title)’ has no entry \(parts[1]) in \(parts[0]).")
            }
            return entry
        }
        let listed: [CoursePages.Lecture]
        do {
            listed = try JSONDecoder().decode(CoursePages.self, from: await file(CoursePages.fileName)).lectures
        } catch let error as DecodingError {
            throw MCPError.invalidInput("\(CoursePages.fileName) could not be read: \(error). It is {\"lectures\": [{\"number\": 1, \"title\": …, \"page\": …, \"text\": \"<file>\", \"quiz\": \"<file>\"}]}.")
        }
        // Every file is read before anything is written, so a missing one changes nothing.
        var prepared: [(lecture: CoursePages.Lecture, address: String, text: String, quiz: [String: Any]?)] = []
        for lecture in listed {
            let address = "\(ConceptCardLink.address(artifact.id))?card=\(lecture.page)"
            guard ConceptCardLink.lecturePage(at: address) != nil else {
                throw MCPError.invalidInput("Lecture \(lecture.number)'s page, \(lecture.page), may hold only letters, digits, dots, hyphens and underscores.")
            }
            let stored = try await content(lecture.text)
            guard let text = stored as? String ?? (stored as? Data).map({ String(decoding: $0, as: UTF8.self) }) else {
                throw MCPError.invalidInput("\(lecture.text) must be text.")
            }
            var quiz: [String: Any]?
            if let path = lecture.quiz {
                let stored = try await content(path)
                let parsed = try (stored as? Data).map { try JSONSerialization.jsonObject(with: $0) } ?? stored
                guard let object = parsed as? [String: Any] else {
                    throw MCPError.invalidInput("\(path) must be an object with learning_points and questions.")
                }
                quiz = object
            }
            prepared.append((lecture, address, text, quiz))
        }

        return try await withStoreGate(.exclusive) {
            let store = try knowledgeStore()
            let courseID = try requireExistingStableCourseID(input: input, store: store)
            var made = 0, refreshed = 0, quizzes = 0
            for (lecture, address, text, quiz) in prepared {
                let known = try store.loadCourseLectures().first { $0.courseName == courseID && $0.number == lecture.number }
                var session = known ?? CourseSession(courseName: courseID, number: lecture.number, title: lecture.title)
                if known == nil || session.title != lecture.title {
                    session.title = lecture.title
                    try store.saveCourseLecture(session)
                }
                let normalized = URLNormalizer.normalize(address)
                if let existing = store.sourceExistsByNormalizedURL(normalized)?.id {
                    let sameText = try store.loadSourceContent(existing) == text
                    let sameTitle = try store.loadSourceForSync(existing)?.title == lecture.title
                    if !sameText || !sameTitle {
                        _ = try updateSourceContent(
                            sourceID: existing, url: nil, content: sameText ? nil : text,
                            title: lecture.title, author: nil, restrictToPluginLabel: nil
                        )
                        refreshed += 1
                    }
                } else {
                    _ = try addSource(
                        url: address, title: lecture.title, sourceType: StudioSourceType.course.rawValue,
                        content: text, parentGroup: courseID, author: nil
                    )
                    made += 1
                }
                // One the learner removed is not brought back, and has no row to file.
                guard let sourceID = store.sourceExistsByNormalizedURL(normalized)?.id else { continue }
                if try !store.loadCourseLectureItems().contains(where: { $0.lectureId == session.id && $0.sourceId == sourceID }) {
                    _ = try addSourceToLecture(lectureID: session.id, sourceID: sourceID, role: CourseLectureItemRole.notes.rawValue)
                }
                if let quiz, try saveLecturePageQuiz(quiz, courseID: courseID, lectureID: session.id, sourceID: sourceID, store: store) {
                    quizzes += 1
                }
            }
            return "Filled the course from ‘\(artifact.title)’: \(prepared.count) lectures listed, \(made) added, \(refreshed) refreshed, \(quizzes) quizzes saved."
        }
    }

    /// Saves a lecture page's quiz when it asks something else than the one stored; true when it did.
    private func saveLecturePageQuiz(
        _ quiz: [String: Any], courseID: String, lectureID: String, sourceID: String, store: KnowledgeStore
    ) throws -> Bool {
        let questions = ((quiz["questions"] as? [[String: Any]]) ?? []).map { question in
            question.merging(["source_id": sourceID]) { given, _ in given }
        }
        let stored = try store.loadCourseQuiz(CourseQuizPlanning.practiceID(courseID: courseID, lectureID: lectureID))
        let storedWords = stored?.questions.map { [$0.question, $0.answer, $0.quote ?? ""] }
        let givenWords = questions.map { question in
            ["question", "answer", "quote"].map { (question[$0] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        guard storedWords != givenWords else { return false }
        var arguments = quiz
        arguments["course_id"] = courseID
        arguments["kind"] = CourseQuiz.Kind.practice.rawValue
        arguments["lecture_ids"] = [lectureID]
        arguments["questions"] = questions
        _ = try saveCourseQuiz(arguments: arguments)
        return true
    }
}
