// MCPToolRegistry: the dispatcher that runs one tool call.
import Foundation
import OSLog

extension MCPToolRegistry {
    /// The tools that hand an assistant a quiz or review to run. Their result
    /// carries how the learner likes to be quizzed (`QuizStyle`), so an
    /// outside assistant asks the way the learner said, as the app's own
    /// tutors do (product owner, 2026-12-03: "implement it everywhere").
    static let quizStyleToolNames: Set<String> = [
        "daily_quiz", "daily_review", "memory_review", "cohort_review",
        "practice_cards", "get_due_cards", "start_review_session", "get_course_quiz",
    ]

    func executeTool(name: String, arguments: [String: Any], hostSessionID: String? = nil, access: MCPAccessContext = .internalFullAccess) async -> String {
        if Self.sourceSnapshotToolNames.contains(name) {
            do {
                return try await store.withSourceSnapshot {
                    await self.executeToolUnstyled(name: name, arguments: arguments, hostSessionID: hostSessionID, access: access)
                }
            } catch {
                return "Error: Could not open a read-only library snapshot for \(name): \(error.localizedDescription)"
            }
        }
        let result = await executeToolUnstyled(name: name, arguments: arguments, hostSessionID: hostSessionID, access: access)
        guard Self.quizStyleToolNames.contains(name) else { return result }
        let style = await MainActor.run { QuizStyle.current }
        return Self.addingQuizStyle(style, to: result)
    }

    /// A quiz tool's result with the learner's quiz style in it: a JSON
    /// object gains `quiz_style` and `quiz_style_instruction`; any other
    /// result gets the instruction as a closing paragraph. Unchanged with no
    /// style saved, and for an error.
    static func addingQuizStyle(_ style: String, to result: String) -> String {
        guard !style.isEmpty, !result.hasPrefix("Error:") else { return result }
        let instruction = "The learner set how they like to be quizzed (quiz_style, in their own words). Follow it in every question you ask in this review; when it asks for pictures, show the source's figures (show_source_image) and ask about what they show."
        if let data = result.data(using: .utf8),
           var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            object["quiz_style"] = style
            object["quiz_style_instruction"] = instruction
            if let encoded = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
               let text = String(data: encoded, encoding: .utf8) {
                return text
            }
        }
        return result + "\n\n" + instruction + "\nQuiz style: " + style
    }

    private func executeToolUnstyled(name: String, arguments: [String: Any], hostSessionID: String?, access: MCPAccessContext) async -> String {
        let hostSessionID = hostSessionID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? hostSessionID : nil
        do {
            // The Settings-parity tools (`MCPTools+AppSettings.swift`) dispatch
            // themselves, so this switch does not grow a case per pane control.
            if let result = try await store.executeSettingsParityTool(name: name, arguments: arguments) {
                return result
            }
            if let result = try await store.executeRunningWorkTool(name: name, arguments: arguments) {
                return result
            }
            if let result = try await store.executeMnemonicReadingTool(name: name, arguments: arguments) {
                return result
            }
            // Ahead of the Canvas edits, whose names include save and restore.
            if let result = try await store.executeCanvasVersionTool(name: name, arguments: arguments) {
                return result
            }
            if let result = try await store.executeKnowledgeMapTool(name: name, arguments: arguments) {
                return result
            }
            if let result = try await store.executeCanvasCatalogTool(name: name, arguments: arguments) {
                return result
            }
            if let result = try await store.executeSlideTool(name: name, arguments: arguments) {
                return result
            }
            if let result = try await store.executeSlideDeckTool(name: name, arguments: arguments) {
                return result
            }
            if let result = try await store.executeSpaceListTool(name: name, arguments: arguments) {
                return result
            }
            if let result = try await store.executePaperReferenceTool(name: name, arguments: arguments) {
                return result
            }
            if let result = try await store.executeCanvasAskTool(name: name, arguments: arguments) {
                return result
            }
            if let result = try await store.executeSourceLevelsTool(name: name, arguments: arguments) {
                return result
            }
            // Memory on the Canvas.
            if let result = try await store.executeCanvasMemoryTool(name: name, arguments: arguments) {
                return result
            }
            if let result = try await store.executeAtlasTool(name: name, arguments: arguments) {
                return result
            }
            if let result = try await store.executeExplainLaterTool(name: name, arguments: arguments, access: access) {
                return result
            }
            if let result = try await store.executeAgentOperationTool(name: name, arguments: arguments) {
                return result
            }
            if let result = try await store.executePodcastSpeakerTool(name: name, arguments: arguments) {
                return result
            }
            // A source's draft deck of cards to check is the learner's own
            // memory state, never a Doc (list_docs leaves it out): every tool
            // that takes a doc_id refuses one and names the card tools.
            // The working memory is kept in the background, never as a Doc
            // (`WorkingMemoryRecords`): the working-note tools read and change it.
            if let docID = (arguments["doc_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) {
                if MemoryCard.isDraftDeckID(docID) {
                    throw MCPError.invalidInput(MCPDataStore.cardDeckIsNoDocMessage(docID: docID, tool: name))
                }
                if WorkingMemoryRecords.contains(docID) {
                    throw MCPError.invalidInput(MCPDataStore.workingMemoryIsNoDocMessage(docID: docID, tool: name))
                }
            }
            // Notes as a graph: linked references, blocks and daily notes.
            if let result = try await store.executeNotesGraphTool(name: name, arguments: arguments) {
                return result
            }
            // Every other tool belongs to one topic's dispatcher, which returns nil for a name it does not run.
            if let result = try await executeLibraryTool(name: name, arguments: arguments, hostSessionID: hostSessionID, access: access) {
                return result
            }
            if let result = try await executeIntegrationsTool(name: name, arguments: arguments, hostSessionID: hostSessionID, access: access) {
                return result
            }
            if let result = try await executeNotebooksTool(name: name, arguments: arguments, hostSessionID: hostSessionID, access: access) {
                return result
            }
            if let result = try await executePagesTool(name: name, arguments: arguments, hostSessionID: hostSessionID, access: access) {
                return result
            }
            if let result = try await executePlanningTool(name: name, arguments: arguments, hostSessionID: hostSessionID, access: access) {
                return result
            }
            if let result = try await executeReviewTool(name: name, arguments: arguments, hostSessionID: hostSessionID, access: access) {
                return result
            }
            if let result = try await executeSourceImportTool(name: name, arguments: arguments, hostSessionID: hostSessionID, access: access) {
                return result
            }
            if let result = try await executeCoursesAndWalkthroughsTool(name: name, arguments: arguments, hostSessionID: hostSessionID, access: access) {
                return result
            }
            if let result = try await executeSourceToolsTool(name: name, arguments: arguments, hostSessionID: hostSessionID, access: access) {
                return result
            }
            return "Unknown tool: \(name)"
        } catch {
            logger.error("Tool \(name) failed: \(error.localizedDescription)")
            return "Error: \(error.localizedDescription)"
        }
    }
}
