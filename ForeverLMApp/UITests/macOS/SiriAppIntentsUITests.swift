import XCTest

// Run the ForeverLM Siri (macOS) scheme with a host compatible with Xcode's
// AppIntentsTesting framework. The framework drives the launched app through
// system pathways and needs a UI test session for its transport.
#if canImport(AppIntentsTesting)
import AppIntentsTesting
#endif

@MainActor
final class SiriAppIntentsUITests: XCTestCase {

    func testEntityQueriesResolveThroughSystemPathways() async throws {
        #if canImport(AppIntentsTesting)
        guard #available(macOS 27.0, *) else {
            throw XCTSkip("App Intents Testing requires macOS 27")
        }

        let bundleID = try XCTUnwrap(ProcessInfo.processInfo.environment["FOREVERLM_SIRI_TEST_APP_ID"],
                                     "The Siri test scheme must supply the target application's bundle identifier")
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }

        let definitions = IntentDefinitions(bundleIdentifier: bundleID)

        // Executes StudioSourceQuery / StudioNotebookQuery via the real App
        // Intents runtime; throwing here means entity registration or query
        // plumbing is broken (empty results are fine — they depend on the
        // local knowledge base).
        let sources = definitions.entities["StudioSourceEntity"]
        _ = try await sources.entities(matching: "the")
        _ = try await sources.suggestedEntities()

        let notebooks = definitions.entities["StudioNotebookEntity"]
        _ = try await notebooks.entities(matching: "a")
        #else
        throw XCTSkip("This Xcode has no App Intents Testing framework")
        #endif
    }
}
