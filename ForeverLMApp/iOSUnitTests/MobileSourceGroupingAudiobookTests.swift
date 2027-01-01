import Foundation
import XCTest
@testable import ForeverLM

/// The headphones on a book's row in Sources → Books: shown once any
/// chapter still in the book has text-to-speech audio on the phone.
final class MobileSourceGroupingAudiobookTests: XCTestCase {
    private func chapter(
        _ id: String,
        book: String = "book-1",
        hasAudio: Bool,
        isArchived: Bool = false
    ) -> MobileCloudSource {
        MobileCloudSource(
            id: id,
            title: "Chapter \(id)",
            subtitle: nil,
            sourceType: "book",
            dateAdded: Date(timeIntervalSinceReferenceDate: 0),
            hasAudio: hasAudio,
            isArchived: isArchived,
            parentGroup: book
        )
    }

    func testABookWithAllItsAudioShowsIt() {
        let chapters = [
            chapter("1", hasAudio: true),
            chapter("2", hasAudio: true),
            chapter("3", hasAudio: true)
        ]
        XCTAssertTrue(MobileSourceGrouping.hasAudio(chapters: chapters))
    }

    func testOneNarratedChapterIsEnough() {
        let chapters = [
            chapter("1", hasAudio: false),
            chapter("2", hasAudio: true),
            chapter("3", hasAudio: false)
        ]
        XCTAssertTrue(MobileSourceGrouping.hasAudio(chapters: chapters))
    }

    func testArchivedChaptersAreNotPartOfTheBook() {
        let chapters = [
            chapter("1", hasAudio: false),
            chapter("2", hasAudio: true, isArchived: true)
        ]
        XCTAssertFalse(MobileSourceGrouping.hasAudio(chapters: chapters))
    }

    func testABookWithoutAudioShowsNothing() {
        XCTAssertFalse(MobileSourceGrouping.hasAudio(chapters: []))
        XCTAssertFalse(MobileSourceGrouping.hasAudio(
            chapters: [chapter("1", hasAudio: false), chapter("2", hasAudio: false)]
        ))
    }

    func testGroupedBooksCarryTheAnswer() {
        var collections = MobileCatalogCollections()
        collections.booksByID["some"] = MobileCloudBook(id: "some", title: "Some", author: nil)
        collections.booksByID["none"] = MobileCloudBook(id: "none", title: "None", author: nil)
        let sources = [
            chapter("s1", book: "some", hasAudio: true),
            chapter("s2", book: "some", hasAudio: false),
            chapter("n1", book: "none", hasAudio: false),
            chapter("n2", book: "none", hasAudio: false)
        ]

        let split = MobileSourceGrouping.groups(ofType: "book", in: sources, collections: collections)
        let byID = Dictionary(uniqueKeysWithValues: split.groups.map { ($0.id, $0) })
        XCTAssertEqual(byID["some"]?.hasAudio, true)
        XCTAssertEqual(byID["none"]?.hasAudio, false)
    }

    func testAnAudiobookLeavesOutNotesAndTheLike() {
        let titles = ["Preface", "1. What is Life?", "Epilogue", "Further Reading", "Notes"]
        XCTAssertEqual(
            BookMatter.audiobookChapters(titles, title: { $0 }),
            ["Preface", "1. What is Life?", "Epilogue"]
        )
        XCTAssertEqual(BookMatter.audiobookChapters(["Notes"], title: { $0 }), ["Notes"])
    }

    // MARK: - Generate Audiobook

    private func pendingIDs(
        _ chapters: [MobileCloudSource],
        preparing: Set<String> = [],
        listeningTo: String? = nil
    ) -> [String] {
        MobileAudiobookPlan.pendingChapters(
            chapters,
            hasAudio: \.hasAudio,
            isPreparing: { preparing.contains($0.id) },
            listeningTo: listeningTo
        ).map(\.id)
    }

    func testAWholeBookIsGeneratedInReadingOrder() {
        let chapters = [
            chapter("1", hasAudio: false),
            chapter("2", hasAudio: true),
            chapter("3", hasAudio: false),
            chapter("4", hasAudio: false, isArchived: true)
        ]
        XCTAssertEqual(pendingIDs(chapters), ["1", "3"])
    }

    /// What the listener reaches next is made first; the chapters behind them
    /// come round at the end.
    func testGenerationStartsAfterTheChapterBeingListenedTo() {
        let chapters = (1...5).map { chapter("\($0)", hasAudio: $0 == 3) }
        XCTAssertEqual(pendingIDs(chapters, listeningTo: "3"), ["4", "5", "1", "2"])
        XCTAssertEqual(pendingIDs(chapters, listeningTo: "not-in-this-book"), ["1", "2", "4", "5"])
    }

    func testAChapterAlreadyBeingGeneratedOrNotYetReadableIsLeftOut() {
        var notReady = chapter("2", hasAudio: false)
        notReady.state = "processing"
        let chapters = [chapter("1", hasAudio: false), notReady, chapter("3", hasAudio: false)]
        XCTAssertEqual(pendingIDs(chapters, preparing: ["1"]), ["3"])
    }

    func testThePlanCountsWhatIsLeftAndWhatIsDone() throws {
        var first = chapter("1", hasAudio: false)
        first.listenableCharacterCount = 9_000
        var second = chapter("2", hasAudio: false)
        second.wordCount = 1_000
        let unsized = chapter("3", hasAudio: false)
        let plan = try XCTUnwrap(MobileAudiobookPlan.plan(
            bookID: "book-1",
            title: "A Book",
            chapters: [first, second, unsized, chapter("4", hasAudio: true)],
            hasAudio: \.hasAudio,
            isPreparing: { _ in false },
            listeningTo: nil,
            provider: "openrouter",
            modelID: "a-model-this-build-has-no-price-for"
        ))
        XCTAssertEqual(plan.chapterIDs, ["1", "2", "3"])
        XCTAssertEqual(plan.readyChapterCount, 1)
        XCTAssertEqual(plan.estimate.sourceCount, 3)
        // A measured length as it stands, a word count at the fallback ratio,
        // and nothing invented for the chapter that has neither.
        XCTAssertEqual(
            plan.estimate.characters,
            9_000 + Int(1_000 * ArticleSpeechCostEstimate.fallbackCharactersPerWord)
        )
        // An unknown price is asked about, never taken for free.
        XCTAssertTrue(plan.isBillable)
        XCTAssertTrue(plan.confirmationMessage.contains("3 chapters"))
        XCTAssertTrue(plan.confirmationMessage.contains("1 chapter is already narrated"))
    }

    /// iOS ends a task whose progress stands still for about 30 seconds.
    func testTheSystemsProgressAlwaysMovesAndNeverBack() {
        var progress = MobileAudiobookTaskProgress()
        progress.report(0.5)
        for _ in 0..<450 {
            let before = progress.shown
            progress.beat()
            XCTAssertGreaterThan(progress.shown, before)
        }
        XCTAssertLessThan(progress.shown, MobileAudiobookTaskProgress.units * 53 / 100)
        let crept = progress.shown
        progress.report(0.4)
        XCTAssertEqual(progress.shown, crept)
    }

    func testABookWithAllItsAudioHasNoPlan() {
        XCTAssertNil(MobileAudiobookPlan.plan(
            bookID: "book-1",
            title: "A Book",
            chapters: [chapter("1", hasAudio: true), chapter("2", hasAudio: true)],
            hasAudio: \.hasAudio,
            isPreparing: { _ in false },
            listeningTo: nil,
            provider: "openrouter",
            modelID: "any"
        ))
    }

    func testTheProgressLineNamesTheChapterInHand() {
        var run = MobileAudiobookGeneration(
            runID: UUID(),
            bookID: "book-1",
            title: "A Book",
            readyChapters: 3,
            totalChapters: 12
        )
        XCTAssertEqual(run.statusLabel, "3 of 12 chapters")
        run.currentChapterTitle = "4. The human side"
        XCTAssertEqual(run.statusLabel, "3 of 12 chapters · 4. The human side")
        run.isWaitingToResume = true
        XCTAssertEqual(run.statusLabel, "Waiting to try again · 3 of 12 chapters")
        XCTAssertEqual(run.fractionCompleted, 0.25, accuracy: 0.0001)
    }

    private func generation(
        _ title: String,
        ready: Int,
        total: Int,
        chapter: String? = nil
    ) -> MobileAudiobookGeneration {
        MobileAudiobookGeneration(
            runID: UUID(),
            bookID: title,
            title: title,
            readyChapters: ready,
            totalChapters: total,
            currentChapterID: chapter
        )
    }

    func testSeveralBooksAreSummedUpOnOneLine() throws {
        XCTAssertNil(MobileAudiobookGeneration.summary(of: [], chapterProgress: { _ in nil }))

        let first = generation("Bioenergetics", ready: 3, total: 12)
        let second = generation("Systems Biology", ready: 0, total: 4, chapter: "s1")
        let alone = try XCTUnwrap(MobileAudiobookGeneration.summary(of: [first], chapterProgress: { _ in nil }))
        XCTAssertEqual(alone.title, "Audiobook · Bioenergetics")
        XCTAssertEqual(alone.detail, "3 of 12 chapters")

        let both = try XCTUnwrap(MobileAudiobookGeneration.summary(of: [first, second], chapterProgress: { id in
            id == "s1"
                ? MobileTextToSpeechGenerationProgress(
                    completedChunks: 5,
                    totalChunks: 10,
                    startedAt: Date(timeIntervalSinceReferenceDate: 0),
                    model: "m"
                )
                : nil
        }))
        XCTAssertEqual(both.title, "2 audiobooks")
        XCTAssertEqual(both.detail, "3 of 16 chapters · Bioenergetics, Systems Biology")
        // A quarter of the first, and an eighth of the second: half of its
        // first chapter of four.
        XCTAssertEqual(both.fractionCompleted, (0.25 + 0.125) / 2, accuracy: 0.0001)
    }

    @MainActor
    func testHidingTheLineLeavesTheBooksGenerating() {
        let vm = MobileAudioReviewViewModel()
        vm.audiobookGenerations = [
            generation("One", ready: 0, total: 2, chapter: "o1"),
            generation("Two", ready: 1, total: 2, chapter: "t2"),
        ]
        vm.hideAudiobookProgress()
        XCTAssertEqual(vm.audiobookGenerations.map(\.isHidden), [true, true])
        XCTAssertTrue(vm.isGeneratingForAudiobook(sourceID: "t2"))
    }

    @MainActor
    func testStoppingOneBookLeavesTheOther() {
        let vm = MobileAudioReviewViewModel()
        vm.audiobookGenerations = [
            generation("One", ready: 0, total: 2, chapter: "o1"),
            generation("Two", ready: 1, total: 2, chapter: "t2"),
        ]
        vm.stopAudiobookGeneration(bookID: "One")
        XCTAssertEqual(vm.audiobookGenerations.map(\.bookID), ["Two"])
        XCTAssertNil(vm.audiobookGeneration(bookID: "One"))
        XCTAssertFalse(vm.isGeneratingForAudiobook(sourceID: "o1"))
    }

    /// "Waiting to resume" used to stay up for as long as the resumed chapter
    /// took, and a second book would have waited for the first one's.
    @MainActor
    func testEveryWaitingBookResumesAtOnceAndSaysSo() {
        let vm = MobileAudioReviewViewModel()
        var one = generation("One", ready: 0, total: 2, chapter: "o1")
        one.isWaitingToResume = true
        var two = generation("Two", ready: 1, total: 2, chapter: "t2")
        two.isWaitingToResume = true
        vm.audiobookGenerations = [one, two]
        vm.pendingTextToSpeechResumes = ["o1": false, "t2": false, "article": true]

        vm.resumeWaitingAudiobooks()

        XCTAssertEqual(vm.audiobookGenerations.map(\.isWaitingToResume), [false, false])
        XCTAssertEqual(vm.audiobookGenerationTasks.count, 2)
        XCTAssertEqual(vm.pendingTextToSpeechResumes, ["article": true])
        XCTAssertEqual(vm.automaticTextToSpeechResumeCounts, ["o1": 1, "t2": 1])

        vm.stopAudiobookGeneration(bookID: "One")
        vm.stopAudiobookGeneration(bookID: "Two")
    }

    // MARK: - The player stays off a screen's bottom toolbar

    /// A phone 870 points tall: the home indicator's safe area ends at 836,
    /// and the player rests from 766 to 836.
    func testThePlayerRisesAboveAScreensBottomToolbar() {
        let reader = MobileShellBarLift.Screen(safeBottom: 792, fullBottom: 870)
        XCTAssertEqual(MobileShellBarLift.lift(barTop: 766, barBottom: 836, screens: [reader]), 44 + MobileShellBarLift.toolbarClearance)
    }

    func testAScreenWithoutAToolbarLeavesThePlayerWhereItRests() {
        let home = MobileShellBarLift.Screen(safeBottom: 836, fullBottom: 870)
        XCTAssertEqual(MobileShellBarLift.lift(barTop: 766, barBottom: 836, screens: [home]), 0)
        XCTAssertEqual(MobileShellBarLift.lift(barTop: 766, barBottom: 836, screens: []), 0)
    }

    /// Where the system hands the bar's inset on, the screen and its toolbar
    /// already end at the bar's top.
    func testAScreenThatEndsAtThePlayerDoesNotLiftIt() {
        let inset = MobileShellBarLift.Screen(safeBottom: 722, fullBottom: 766)
        XCTAssertEqual(MobileShellBarLift.lift(barTop: 766, barBottom: 836, screens: [inset]), 0)
    }

    func testAnEmptyBarIsNotLifted() {
        let reader = MobileShellBarLift.Screen(safeBottom: 792, fullBottom: 870)
        XCTAssertEqual(MobileShellBarLift.lift(barTop: 836, barBottom: 836, screens: [reader]), 0)
    }
}
