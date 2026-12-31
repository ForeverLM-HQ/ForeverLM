import Foundation
import Testing
@testable import ForeverLM

/// Names in place of "Speaker 1" (product owner, 2026-12-30): what the reader
/// shows, which answers are believed, and the second look an episode gets.
@Suite("Podcast speaker names")
@MainActor
struct PodcastSpeakerNamesTests {
    static let transcript = """
    [SPEAKER_1]
    You're listening to Making Sense with Sam Harris. This is the free version of the podcast.

    [SPEAKER_2]
    I am here with Kevin Roose. Kevin, thanks for joining me.

    [SPEAKER_3]
    Thank you so much for having me, Sam.

    [SPEAKER_2]
    Well, you have written the first proper history of this.

    [SPEAKER_3]
    I have had several fields in my career as a journalist.

    [SPEAKER_1]
    Members can hear the full conversation by subscribing.
    """

    private func segment(_ index: Int, _ id: String, _ text: String) -> PodcastTranscriptSegment {
        PodcastTranscriptSegment(
            index: index, speakerID: id, speakerLabel: id, startTime: nil, endTime: nil, text: text
        )
    }

    @Test("The reader finds stored names although an ad read was taken out")
    func overridesSurviveRemovedText() {
        let raw = [
            segment(0, "SPEAKER_1", "This show is brought to you by a mattress. Welcome back to the show, everyone, today we talk about mitochondria."),
            segment(1, "SPEAKER_2", "Thank you for having me on, it is a real pleasure to be here."),
            segment(2, "SPEAKER_3", "Order now and get ten percent off your first mattress."),
        ]
        let stored = """
        [Aastha Jain]
        Welcome back to the show, everyone, today we talk about mitochondria.

        [SPEAKER_2]
        Thank you for having me on, it is a real pleasure to be here.
        """
        #expect(
            PodcastSpeakerNameInference.displayNameOverrides(rawSegments: raw, storedTranscript: stored)
                == ["SPEAKER_1": "Aastha Jain"]
        )
    }

    @Test("The bracketed label counts when a turn carries two")
    func bracketedLabelCounts() {
        let turns = PodcastSpeakerNameInference.labelledTurns(in: "**Speaker 1:** [SPEAKER_2]\nThat's amazing.\n\n**Speaker 2:** You must be proud.")
        #expect(turns.map(\.speakerID) == ["SPEAKER_2", "SPEAKER_2"])
        #expect(turns.map(\.text) == ["That's amazing.", "You must be proud."])
    }

    @Test("One person may have two numbers, but not the two sides of a conversation")
    func sharedNames() {
        let split = ["SPEAKER_1": "Sam Harris", "SPEAKER_2": "Sam Harris", "SPEAKER_3": "Kevin Roose"]
        #expect(PodcastSpeakerNameInference.withoutMixedUpNames(split, transcript: Self.transcript) == split)

        let talk = (0..<6).map { "[SPEAKER_\($0 % 2 + 1)]\nSentence number \($0) here." }.joined(separator: "\n\n")
        #expect(PodcastSpeakerNameInference.withoutMixedUpNames(
            ["SPEAKER_1": "Nick Lane", "SPEAKER_2": "Nick Lane"], transcript: talk
        ).isEmpty)
    }

    @Test("Names go in over every turn, once, and two can change places")
    func namingReplacesLabels() {
        let doubled = "**Speaker 1:**\n[SPEAKER_1]\nHello.\n\n**Speaker 2:** Hi."
        #expect(
            PodcastSpeakerNameInference.naming(["SPEAKER_1": "Ann", "SPEAKER_2": "Bob"], in: doubled)
                == "[Ann]\nHello.\n\n**Bob:** Hi."
        )
        #expect(
            PodcastSpeakerNameInference.naming(["Ann": "Bob", "Bob": "Ann"], in: "[Ann]\nHello.\n\n[Bob]\nHi.")
                == "[Bob]\nHello.\n\n[Ann]\nHi."
        )
    }

    private func makeStorage() async throws -> (StorageService, URL) {
        let (storage, root) = try PodcastTranscriptAuditDrainTests.makeStorage("speakers")
        try await storage.saveSource(PodcastTranscriptAuditDrainTests.episode(id: "agi", trackID: 499))
        try await storage.saveTranscript("agi", Self.transcript)
        try await storage.queuePodcastSpeakerNaming(sourceIDs: ["agi"])
        return (storage, root)
    }

    private func service(_ storage: StorageService, answers: @escaping @Sendable () throws -> String) -> PodcastSpeakerNamingService {
        PodcastSpeakerNamingService(
            storage: storage,
            aiService: AIService(),
            runsPaidCleanup: true,
            config: { AITaskConfig(provider: .openRouter, apiKey: "", model: "test/model") },
            ask: { _, _, _ in try answers() }
        )
    }

    @Test("A queued episode gets its names, and one nobody says is not used")
    func namesQueuedEpisode() async throws {
        let (storage, root) = try await makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        let result = await service(storage) {
            #"{"SPEAKER_1": "Jane Invented", "SPEAKER_2": "Sam Harris", "SPEAKER_3": "Kevin Roose"}"#
        }.drain()

        #expect(result.namedSourceIDs == ["agi"])
        #expect(result.remainingCount == 0)
        let stored = try #require(try await storage.performStoreWork { try $0.loadSourceContent("agi") })
        #expect(stored.contains("[Sam Harris]\nI am here with Kevin Roose."))
        #expect(stored.contains("[Kevin Roose]\nThank you so much"))
        #expect(PodcastSpeakerNameInference.numberedSpeakers(in: stored) == ["SPEAKER_1"])
    }

    @Test("A label is no evidence for its own name")
    func labelsDoNotVouchForThemselves() {
        let transcript = "[Dwarkesh Patel]\nToday our guest is Cristal Hill.\n\n[SPEAKER_2]\nThank you."
        let found = ["SPEAKER_1": "Dwarkesh Patel", "SPEAKER_2": "Cristal Hill"]
        #expect(
            PodcastSpeakerNameInference.borneOut(found, title: "Protein", showName: "Healthspan", transcript: transcript)
                == ["SPEAKER_2": "Cristal Hill"]
        )
        #expect(!PodcastSpeakerNameInference.isValidPersonName("NEXT"))
    }

    @Test("Whoever says \"I'm your host\" is the host, whatever the model answered")
    func hostsAreHeeded() {
        let turns = (0..<4).map { "[SPEAKER_1]\nAnswer \($0).\n\n[SPEAKER_2]\nQuestion \($0), Nick." }.joined(separator: "\n\n")
        let transcript = "[SPEAKER_1]\nHey, everyone, I'm your host, Peter Attia. At the end of this\n\n" + turns
        let right = ["SPEAKER_1": "Peter Attia", "SPEAKER_2": "Nick Stenson"]
        #expect(PodcastSpeakerNameInference.introducedHosts(
            in: "[SPEAKER_1]\nI'm your host, Dr. Bret Scher. Metabolic health is next."
        ) == ["SPEAKER_1": "Bret Scher"])
        #expect(PodcastSpeakerNameInference.introducedHosts(in: transcript) == ["SPEAKER_1": "Peter Attia"])
        #expect(PodcastSpeakerNameInference.heedingHosts(
            ["SPEAKER_1": "Nick Stenson", "SPEAKER_2": "Peter Attia"], transcript: transcript
        ) == right)
        #expect(PodcastSpeakerNameInference.heedingHosts(right, transcript: transcript) == right)
        #expect(PodcastSpeakerNameInference.heedingHosts([:], transcript: transcript) == ["SPEAKER_1": "Peter Attia"])
        #expect(PodcastSpeakerNameInference.heedingHosts(["SPEAKER_2": "Peter Attia"], transcript: transcript)
            == ["SPEAKER_1": "Peter Attia"])
    }

    @Test("A number doesn't get the name of somebody it talks to")
    func namesAlreadyThereAreNotMerged() {
        let turns = (0..<4).map { "[Peter Attia]\nAnswer \($0).\n\n[SPEAKER_2]\nQuestion \($0)." }.joined(separator: "\n\n")
        let mixed = "[SPEAKER_2]\nHey, everyone, I'm your host, Peter Attia. Welcome.\n\n" + turns
        for answer in [["SPEAKER_2": "Nick Stenson"], ["SPEAKER_2": "Peter Attia"], [:]] {
            #expect(PodcastSpeakerNameInference.borneOut(
                answer, title: "Nick Stenson asks", showName: "The Drive", transcript: mixed
            ).isEmpty)
        }
        // A recorded opening under a number of its own is still the host's.
        let opening = "[SPEAKER_3]\nHey, everyone, I'm your host, Peter Attia. Welcome.\n\n" + turns
        #expect(PodcastSpeakerNameInference.borneOut(
            [:], title: "AMA", showName: "The Drive", transcript: opening
        ) == ["SPEAKER_3": "Peter Attia"])
    }

    @Test("A private feed's subscriber isn't one of its speakers")
    func subscriberIsNoSpeaker() {
        let feed = "The Drive - Private Subscriber Feed (🔓 for Robin Vale)"
        #expect(PodcastSpeakerNameInference.withoutSubscriber(feed) == "The Drive - Private Subscriber Feed")
        #expect(PodcastSpeakerNameInference.borneOut(
            ["SPEAKER_1": "Robin Vale"], title: "AMA 76", showName: feed, transcript: "[SPEAKER_1]\nHow are you doing?"
        ).isEmpty)
    }

    @Test("A usual speaker nobody names counts only when no other show has them")
    func usualSpeakersAreTheShowsOwn() async throws {
        let (storage, root) = try PodcastTranscriptAuditDrainTests.makeStorage("usual-speakers")
        defer { try? FileManager.default.removeItem(at: root) }
        for number in 1...4 {
            let id = "episode-\(number)"
            var episode = PodcastTranscriptAuditDrainTests.episode(id: id, trackID: Int64(number))
            if number == 4 { episode.domain = "Another Show" }
            try await storage.saveSource(episode)
            try await storage.saveTranscript(id, """
            [Dwarkesh Patel]
            Welcome to episode \(number).

            [\(number == 4 ? "Someone Else" : "Ti Morse")]
            This is a show about medicine.
            """)
        }
        let usual = try await storage.performStoreWork {
            try $0.usualPodcastSpeakers(showName: "A Show", excluding: "episode-3")
        }
        #expect(usual == ["Ti Morse"])
    }

    @Test("NEXT is taken out as a speaker, and a sentence it cut is whole again")
    func nextIsNoSpeaker() async throws {
        let text = """
        [Peter Attia]
        That is literally an operation

        **NEXT:** that is only designed for throwers. The benefits are

        **Next:** , as I said, clear.

        **Next:** I drew a schematic.
        """
        #expect(PodcastSpeakerNameInference.withoutNextAsSpeaker(text) == """
        [Peter Attia]
        That is literally an operation that is only designed for throwers. The benefits are, as I said, clear.

        I drew a schematic.
        """)
        #expect(StudioViewModel.normalizedPodcastTranscriptSpeakerLabelOffMain("NEXT") == nil)

        let (storage, root) = try await makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        try await storage.saveTranscript("agi", text, allowsShorterTranscript: true)
        #expect(await service(storage) { "{}" }.removeNextAsSpeaker() == ["agi"])
        #expect(try await storage.performStoreWork { try $0.loadSourceContent("agi") }
            == PodcastSpeakerNameInference.withoutNextAsSpeaker(text))
        #expect(try await storage.performStoreWork { try $0.podcastsWithNextAsSpeaker() }.isEmpty)
    }

    @Test("The audio's speaker holds for a whole turn, whoever formatting named inside it")
    func labelsInsideTurnsGo() async throws {
        let text = """
        [Peter Attia]
        Here is today's question, about magnesium

        **Nick Stenson:** . And I take three forms

        **Nick Stenson:**  of it every day. We talk

        **Unlabeled:** about sleep.

        **Peter Attia:**  So where do these numbers come from?

        **Dena Dubal:** From a trial.

        [Nick Stenson]
        **Peter Attia:** , welcome back. How are you?

        **Nick Stenson:**

        [Peter Attia]
        Good.
        """
        let corrected = """
        [Peter Attia]
        Here is today's question, about magnesium. And I take three forms of it every day. We talk about sleep.

        So where do these numbers come from?

        **Dena Dubal:** From a trial.

        [Nick Stenson]
        , welcome back. How are you?

        [Peter Attia]
        Good.
        """
        #expect(PodcastSpeakerNameInference.withoutLabelsInsideTurns(text) == corrected)
        #expect(PodcastSpeakerNameInference.withoutLabelsInsideTurns(corrected) == corrected)

        // Nothing is wrong, or the audio heard only one person: all stays.
        for untouched in [
            "[Ann]\nHello.\n\n**Ann:** Again.\n\n[Bob]\nHi.",
            "**Ann:**\n[Ann]\nHello.\n\n**Bob:**\n[Bob]\nHi.",
            "[Ann]\nHello.\n\n**Bob:** Hi.\n\n**Ann:** Welcome.",
        ] {
            #expect(PodcastSpeakerNameInference.withoutLabelsInsideTurns(untouched) == untouched)
        }

        let (storage, root) = try await makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        let name = "labels-inside-turns-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try await storage.saveTranscript("agi", text, allowsShorterTranscript: true)
        let (first, second) = await Preferences.$binding.withValue(PreferenceStorageBinding(backing: defaults)) {
            let first = await service(storage) { "{}" }.removeLabelsInsideTurns()
            let second = await service(storage) { "{}" }.removeLabelsInsideTurns()
            return (first, second)
        }
        #expect(first == ["agi"])
        #expect(try await storage.performStoreWork { try $0.loadSourceContent("agi") } == corrected)
        #expect(second.isEmpty)
    }

    @Test("An answer that can't be read is tried again later, and the transcript stays")
    func unreadableAnswerWaits() async throws {
        let (storage, root) = try await makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        let result = await service(storage) { "I think this is Sam Harris." }.drain()

        #expect(result.settledCount == 0)
        #expect(result.errorMessage != nil)
        #expect(try await storage.performStoreWork { try $0.podcastSpeakerNamingQueueCount() } == 0)
        let later = Date().addingTimeInterval(2 * 60 * 60)
        #expect(try await storage.performStoreWork { try $0.podcastSpeakerNamingQueueCount(now: later) } == 1)
        #expect(try await storage.performStoreWork { try $0.loadSourceContent("agi") } == Self.transcript)
    }
}
