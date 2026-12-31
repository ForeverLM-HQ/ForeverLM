import Foundation
import OSLog

private let talkPointsLogger = Logger(subsystem: "com.foreverlm", category: "TalkPoints")

/// A stretch of a talk that a model writes as points in one request: its sentences,
/// numbered from 1, and where the slide changes.
///
/// Free models differ a lot, and the router picks another one for each request, so
/// no answer is taken on trust: `read` refuses one that leaves sentences out, makes
/// numbers up, or sums up what it should write down.
struct TalkPart: Equatable, Sendable {
    /// The number in the whole talk of the first sentence, from 0.
    let first: Int
    let sentences: [SpokenWords.TimedSentence]
    /// Which of the sentences, from 0, are the first over a new slide.
    let slideStarts: Set<Int>

    /// Names the part in the record of what was written.
    var key: String { "\(first + 1)-\(first + sentences.count)" }

    struct Unusable: LocalizedError, Equatable {
        let reason: String
        var errorDescription: String? { "The points can't be used: \(reason)." }
    }

    // MARK: Cutting a talk up

    /// A part ends at the first new slide after this many sentences or words: few enough that
    /// a weak model writes them all down instead of summing up,
    private static let sentencesPerPart = 35
    private static let wordsPerPart = 700
    /// and wherever it is after this many.
    private static let mostSentences = 60
    private static let mostWords = 1_200

    /// The parts of a source's text. None where it has no slides or no times.
    static func parts(of content: String) -> [TalkPart] {
        let parsed = YouTubeSlideContentParser.parse(content)
        let segments = YouTubeTranscriptDisplayParser.parse(parsed.transcriptContent).segments
            .compactMap { segment -> (start: Double, text: String)? in
                guard let start = YouTubeTranscriptTime.seconds(from: segment.startTime) else { return nil }
                return (start, segment.text)
            }
        guard !segments.isEmpty, !parsed.slides.isEmpty else { return [] }
        let changes = SlideSpeech(slides: parsed.displaySlides, transcript: parsed.transcriptContent).stretches.map(\.start)
        return parts(of: SpokenWords.timedSentences(segments), slideChanges: changes)
    }

    static func parts(of sentences: [SpokenWords.TimedSentence], slideChanges: [Double]) -> [TalkPart] {
        let changes = slideChanges.sorted()
        var next = 0
        var parts: [TalkPart] = []
        var first = 0
        var words = 0
        var starts: Set<Int> = []
        func close(before index: Int) {
            guard index > first else { return }
            parts.append(TalkPart(first: first, sentences: Array(sentences[first..<index]), slideStarts: starts))
            first = index
            words = 0
            starts = []
        }
        for (index, sentence) in sentences.enumerated() {
            var isStart = false
            while next < changes.count, changes[next] <= (sentence.start + sentence.end) / 2 {
                isStart = true
                next += 1
            }
            let count = index - first
            if (isStart && (count >= sentencesPerPart || words >= wordsPerPart)) || count >= mostSentences || words >= mostWords {
                close(before: index)
            }
            if isStart { starts.insert(index - first) }
            words += Self.wordCount(sentence.text)
        }
        close(before: sentences.count)
        return parts
    }

    // MARK: The request

    static let instructions = """
    You turn what a speaker said in a talk into nested points that are easy to read. The transcript comes as numbered sentences. A line "# new slide" says that the slide changes there.

    Write lines of two kinds, and nothing else:
    12-14 A point, in plain words
    - what supports it: a reason, an example, a number, a detail

    Rules:
    - The numbers before a point are the sentences it covers, together with the lines under it: one sentence (12) or a few in a row (12-14). At most 6.
    - Every sentence belongs to a point, in order, none skipped. Go from the first number to the last.
    - Keep all the content: every claim, name, number, example, aside and question. Leave out only fillers, repetitions and false starts. The result is about half as long as the transcript. It is not a summary.
    - Never say a thing twice: a line under a point adds to the point, it does not repeat it.
    - Put what supports a point under it, with "- ". For a detail of a supporting line, use two spaces and "- ". A point that needs no support stands alone.
    - Start a new point where the slide changes. Never join sentences from two slides in one point.
    - Say it directly ("Mitochondria move", not "The speaker says that mitochondria move"). Keep the speaker's own terms, and "I" and "we" where it is about what they did.
    - Add nothing that was not said. Correct a word only when the captions clearly misheard it.
    - Write in the language of the transcript. No headings, no bold, no introduction.

    Example, about something else. Transcript:
    1 So what we did is we put these new shelves in the bakery for about two weeks.
    2 And the first thing we saw, which was really surprising to us, is that the customers stayed longer.
    3 They stayed about 30% longer actually.
    # new slide
    4 Now why would that happen?
    5 One idea is that they see more bread, because you know, the shelves are lower.
    6 The other idea is that the queue moves slower.

    Answer:
    1-3 With new shelves in the bakery for two weeks, customers stayed longer
    - by about 30%, which was a surprise
    4-6 Why would that happen? There are two ideas
    - they see more bread, because the shelves are lower
    - the queue moves slower
    """

    var request: String {
        var lines: [String] = []
        for (index, sentence) in sentences.enumerated() {
            if slideStarts.contains(index) { lines.append("# new slide") }
            lines.append("\(index + 1) \(sentence.text)")
        }
        return "Transcript, sentences 1 to \(sentences.count):\n\n" + lines.joined(separator: "\n")
    }

    // MARK: Reading the answer

    /// The sentences one point may cover. Good answers often had 13 to 15 short ones under a
    /// point; whether it sums them up is for `checkEach`.
    private static let mostSentencesPerPoint = 20
    /// Shares of the transcript's words. Points written by hand for a talk have 0.40 to
    /// 0.59 of its words, 0.54 to 0.73 of its different long words, and 0.83 to 0.90 of
    /// their own long words from it.
    private static let leastWords = 0.33
    private static let mostWordsKept = 0.95
    private static let leastWordsShared = 0.40
    private static let leastWordsFromTalk = 0.60

    /// The same for a single point, against the sentences it covers and two on either
    /// side. By hand none is under 0.5, and one in forty of the long ones is under 0.3.
    private static let leastWordsFromSentences = 0.5
    private static let leastWordsOfLongPoint = 0.3

    private struct Draft {
        let from: Int
        let to: Int
        var point: TalkPoint
        var firstIndent: Int?

        var text: String { ([point.text] + point.under.map(\.text)).joined(separator: " ") }
    }

    /// The points in a model's answer. Throws `Unusable` for an answer that does not
    /// hold what was said. A few sentences it passed over are added as they were said.
    func read(_ answer: String) throws -> [TalkPoint] {
        var drafts: [Draft] = []
        for line in answer.replacingOccurrences(of: "**", with: "").components(separatedBy: .newlines) {
            let words = line.trimmingCharacters(in: .whitespaces)
            if words.isEmpty || words.hasPrefix("#") || words.hasPrefix("```") { continue }
            if let mark = words.first, "-•*–◦".contains(mark), let last = drafts.indices.last {
                let text = words.dropFirst().trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { continue }
                let indent = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }
                let base = drafts[last].firstIndent ?? indent
                drafts[last].firstIndent = base
                let deepest = min(3, (drafts[last].point.under.last?.level ?? 0) + 1)
                drafts[last].point.under.append(SpokenPoint(level: min(1 + max(0, indent - base) / 2, deepest), text: text))
                continue
            }
            guard let (from, to, text) = Self.numbered(words) else { throw Unusable(reason: "a line is no point") }
            guard from >= 1, to >= from, to <= sentences.count, from >= drafts.last?.from ?? 1 else {
                throw Unusable(reason: "the sentence numbers are wrong")
            }
            guard to - from < Self.mostSentencesPerPoint else { throw Unusable(reason: "one point covers \(to - from + 1) sentences") }
            drafts.append(Draft(from: from, to: to, point: TalkPoint(start: sentences[from - 1].start, end: sentences[to - 1].end, text: text)))
        }
        let covered = Set(drafts.flatMap { Array($0.from...$0.to) })
        let left = (1...max(1, sentences.count)).filter { !covered.contains($0) }
        guard left.count <= max(2, sentences.count / 10) else { throw Unusable(reason: "\(left.count) of \(sentences.count) sentences are left out") }
        try check(drafts, said: covered.sorted().map { sentences[$0 - 1].text }.joined(separator: " "))

        guard !left.isEmpty else { return drafts.map(\.point) }
        var kept: [(number: Int, point: TalkPoint)] = drafts.map { ($0.from, $0.point) }
        for number in left {
            // Before the first point that starts after it: the points are in order.
            let place = kept.firstIndex { $0.number > number } ?? kept.count
            kept.insert((number, point(saying: sentences[number - 1])), at: place)
        }
        return kept.map(\.point)
    }

    /// The part's sentences, for one that no model wrote well enough.
    var asSaid: [TalkPoint] { sentences.map { point(saying: $0) } }

    private func point(saying sentence: SpokenWords.TimedSentence) -> TalkPoint {
        TalkPoint(start: sentence.start, end: sentence.end, text: sentence.text)
    }

    private func check(_ drafts: [Draft], said: String) throws {
        let written = drafts.map(\.text).joined(separator: " ")
        let saidWords = Self.wordCount(said)
        guard saidWords >= 40 else { return }
        let share = Double(Self.wordCount(written)) / Double(saidWords)
        guard share >= Self.leastWords else { throw Unusable(reason: "it keeps only \(Int(share * 100))% of the words") }
        guard share <= Self.mostWordsKept else { throw Unusable(reason: "it is the transcript again") }
        if drafts.count >= 15 {
            guard drafts.reduce(0, { $0 + $1.point.under.count }) * 5 >= drafts.count else { throw Unusable(reason: "nothing stands under the points") }
        }

        let long = Self.longWords(said), writtenLong = Self.longWords(written)
        if long.count >= 20, !writtenLong.isEmpty {
            let shared = Double(long.intersection(writtenLong).count)
            guard shared / Double(long.count) >= Self.leastWordsShared else { throw Unusable(reason: "too much of what was said is missing") }
            guard shared / Double(writtenLong.count) >= Self.leastWordsFromTalk else { throw Unusable(reason: "it says things that were not said") }
        }

        try checkEach(drafts)

        let numbers = Self.numbers(said), writtenNumbers = Self.numbers(written)
        let lost = numbers.subtracting(writtenNumbers)
        guard lost.count <= max(2, numbers.count / 4) else { throw Unusable(reason: "numbers are missing") }
        // "Fifty percent" may become "50%".
        let hasSpelledNumbers = !Self.numberWords.isDisjoint(with: said.lowercased().split { !$0.isLetter }.map(String.init))
        let added = writtenNumbers.subtracting(numbers).filter { $0.count > 1 }
        guard added.isEmpty || (hasSpelledNumbers && added.count <= 3) else { throw Unusable(reason: "it has numbers that were not said") }
    }

    /// The whole can pass while one point is made up (a model once gave the example of the
    /// instructions as an answer), sums up a minute in a line, or says everything twice.
    private func checkEach(_ drafts: [Draft]) throws {
        var long = 0, thin = 0, lines = 0, repeated = 0
        for draft in drafts {
            let own = sentences[(draft.from - 1)...(draft.to - 1)].map(\.text).joined(separator: " ")
            let around = sentences[max(0, draft.from - 3)..<min(sentences.count, draft.to + 2)].map(\.text).joined(separator: " ")
            let words = Self.longWords(draft.text)
            if words.count >= 4, Double(words.intersection(Self.longWords(around)).count) < Self.leastWordsFromSentences * Double(words.count) {
                throw Unusable(reason: "a point says what its sentences do not")
            }
            let ownWords = Self.wordCount(own)
            if ownWords >= 40 {
                long += 1
                if Double(Self.wordCount(draft.text)) < Self.leastWordsOfLongPoint * Double(ownWords) { thin += 1 }
            }
            let head = Self.longWords(draft.point.text)
            for line in draft.point.under {
                let words = Self.longWords(line.text)
                guard !words.isEmpty else { continue }
                lines += 1
                if Double(words.intersection(head).count) >= 0.8 * Double(words.count) { repeated += 1 }
            }
        }
<<<<<<< HEAD
        let told = drafts.reduce(0) { $0 + $1.text.lowercased().components(separatedBy: "the speaker").count - 1 }
        let isSaid = sentences.contains { $0.text.localizedCaseInsensitiveContains("the speaker") }
        guard told <= 1 || isSaid else { throw Unusable(reason: "it tells about the speaker") }
=======
>>>>>>> 3227223b703378e12ec7421704710c9f05b74082
        guard thin <= max(1, long / 6) else { throw Unusable(reason: "\(thin) points sum up what was said") }
        guard repeated <= max(1, lines / 5) else { throw Unusable(reason: "\(repeated) lines repeat the point above them") }
    }

    /// "12-14 text", also as "[12-14] text" or "12–14: text".
    private static func numbered(_ line: String) -> (from: Int, to: Int, text: String)? {
        var rest = Substring(line)
        func skipSpaces() { rest = rest.drop(while: \.isWhitespace) }
        func number() -> Int? {
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            rest = rest.dropFirst(digits.count)
            return digits.count <= 5 ? Int(digits) : nil
        }
        if rest.first == "[" { rest = rest.dropFirst() }
        guard let from = number() else { return nil }
        var to = from
        let afterFrom = rest
        skipSpaces()
        if rest.first == "-" || rest.first == "–" {
            rest = rest.dropFirst()
            skipSpaces()
            guard let end = number() else { return nil }
            to = end
        } else {
            rest = afterFrom
        }
        if rest.first == "]" { rest = rest.dropFirst() }
        if let mark = rest.first, ".:)".contains(mark) { rest = rest.dropFirst() }
        guard rest.first?.isWhitespace == true else { return nil }
        let text = rest.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : (from, to, text)
    }

    private static func wordCount(_ text: String) -> Int { text.split(whereSeparator: \.isWhitespace).count }

    /// The beginnings of the words of five letters and more: "respires" and "respiration" are one.
    private static func longWords(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter }.filter { $0.count >= 5 }.map { String($0.prefix(5)) })
    }

    /// "1,200" and "1200" are one number.
    private static func numbers(_ text: String) -> Set<String> {
        var found: Set<String> = []
        for run in text.split(whereSeparator: { !($0.isASCII && $0.isNumber) && $0 != "." && $0 != "," }) {
            let number = run.trimmingCharacters(in: CharacterSet(charactersIn: ".,")).replacingOccurrences(of: ",", with: "")
            if !number.isEmpty { found.insert(number) }
        }
        return found
    }

    private static let numberWords: Set<String> = [
        "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
        "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand", "half",
    ]
}

// MARK: - What was written so far

/// The parts written, so that a quit costs one request at most, and the day's requests.
struct TalkPointsLedger: Codable, Sendable {
    struct Talk: Codable, Sendable {
        /// Points as `TalkPoint.written` gives them, by `TalkPart.key`.
        var written: [String: String] = [:]
        var failures: [String: Int] = [:]
        /// Parts that stand as they were said, since no model wrote them well.
        var asSaid: Set<String> = []
        var parts = 0
    }

    var day = ""
    var requests = 0
    var talks: [String: Talk] = [:]
    /// Talks that could not be written, and when.
    var setAside: [String: Date] = [:]

    private static var file: URL {
        ForeverLMRuntimeIdentity.applicationSupportRootURL
            .appendingPathComponent("Caches", isDirectory: true)
            .appendingPathComponent("TalkPoints", isDirectory: true)
            .appendingPathComponent("progress.json")
    }

    static func load() -> TalkPointsLedger {
        guard let data = try? Data(contentsOf: file) else { return TalkPointsLedger() }
        return (try? JSONDecoder().decode(TalkPointsLedger.self, from: data)) ?? TalkPointsLedger()
    }

    func save() {
        do {
            try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(self).write(to: Self.file, options: .atomic)
        } catch {
            talkPointsLogger.error("Progress could not be saved: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// The one writing of points that runs at a time.
@MainActor
final class TalkPointsPass {
    var task: Task<Void, Never>?
    /// Another talk came in, or one was asked for: look again at which goes first.
    var looksAgain = false
    /// Talks somebody asked for, which go before the others.
    var asked: [String] = []
    /// Until when it waits, and why.
    var waitsUntil: Date?
    var problem: String?
    var ledger: TalkPointsLedger?

    /// OpenRouter allows a thousand requests a day on its free models, for everything in
    /// the app together. The rest is for the papers on slides and for what is imported.
    static let requestsPerDay = 600

    /// The days OpenRouter counts by.
    static func day(_ date: Date = Date()) -> String { String(date.ISO8601Format().prefix(10)) }

    static func nextDay(after date: Date = Date()) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.startOfDay(for: date).addingTimeInterval(86_400 + 300)
    }

    var requestsToday: Int {
        guard let ledger, ledger.day == Self.day() else { return 0 }
        return ledger.requests
    }

    func countRequest() {
        let day = Self.day()
        if ledger?.day != day {
            ledger?.day = day
            ledger?.requests = 0
        }
        ledger?.requests += 1
    }

    func save() async {
        guard let ledger else { return }
        await Task.detached(priority: .utility) { ledger.save() }.value
    }
}

/// How far the writing of a talk is, for the tool that asked for it.
struct TalkPointsProgress: Sendable {
    let partsWritten: Int
    let parts: Int
    let partsAsSaid: Int
    let refusedAnswers: Int
    let requestsToday: Int
    let waitsUntil: Date?
    let problem: String?
}

// MARK: - Going through the talks

extension StudioViewModel {
    /// About twenty requests a minute are allowed, for everything in the app.
    private static let talkPointsPace: Duration = .seconds(12)
    private static let triesPerTalkPart = 8
    /// Requests to a model have no time limit of their own, and a free one can stay silent
    /// for good: the very first request had no answer after seven minutes. Then another
    /// is asked.
    private nonisolated static let longestTalkPointsAnswer = 240.0
    private nonisolated static let talkPointsLabel = "talk_points"
    private static let triesTalkAgain: TimeInterval = 30 * 86_400

    /// Has OpenRouter's free models write what was said in each talk with slides as nested
    /// points (product owner, 2026-12-31: "for all slides", "do it using openrouter free
    /// model router", "for new videos that get ingested too"). The newest talk goes first, so a new one
    /// has its points soon after its slides. Never a model that costs money, and never a
    /// meeting: free models may keep what they are given. When the day's requests are used
    /// it goes on the next day.
    ///
    /// Runs while the learner has it turned on. A talk asked for by `first` is written either way.
    func writeTalkPointsSoon(first sourceID: String? = nil) {
        guard !ForeverLMRuntimeIdentity.isTestHost, PaidSourceCleanupPolicy.runsPaidCleanup else { return }
        let pass = talkPointsPass
        if let sourceID, !pass.asked.contains(sourceID) { pass.asked.append(sourceID) }
        guard sourceID != nil || Preferences.value(Prefs.Readers.writesTalkPoints) else { return }
        pass.looksAgain = true
        guard pass.task == nil else { return }
        pass.task = Task(priority: .utility) { [weak self] in
            await self?.writeTalkPoints()
            self?.talkPointsPass.task = nil
        }
    }

    func talkPointsProgress(of sourceID: String) -> TalkPointsProgress {
        let pass = talkPointsPass
        let talk = pass.ledger?.talks[sourceID]
        return TalkPointsProgress(
            partsWritten: talk?.written.count ?? 0, parts: talk?.parts ?? 0, partsAsSaid: talk?.asSaid.count ?? 0,
            refusedAnswers: talk?.failures.values.reduce(0, +) ?? 0,
            requestsToday: pass.requestsToday, waitsUntil: pass.waitsUntil, problem: pass.problem
        )
    }

    private enum TalkPointsStep {
        case goOn
        case wait(until: Date, because: String)
    }

    private func writeTalkPoints() async {
        let pass = talkPointsPass
        if pass.ledger == nil {
            pass.ledger = await Task.detached(priority: .utility) { TalkPointsLedger.load() }.value
        }
        while !Task.isCancelled {
            pass.looksAgain = false
            let step: TalkPointsStep
            if !hasCompletedInitialQueueLoad || activeTeamID != nil || screenRecordScope != nil || ScreenRecordMode.isEffective {
                step = .wait(until: Date().addingTimeInterval(600), because: "The library is not open.")
            } else {
                let next = await nextTalkToWrite()
                guard let sourceID = next.sourceID else {
                    guard next.othersAreCut else { break }
                    await wait(until: Date().addingTimeInterval(1_800), because: "The slides of the talks left are still being put together.")
                    continue
                }
                guard let model = await Task.detached(priority: .utility, operation: { Self.modelForTalkPoints() }).value else {
                    pass.problem = "OpenRouter's free models can't be used: there is no key, or models that train on what they are sent are hidden."
                    talkPointsLogger.notice("Talks are not written as points: no free model")
                    return
                }
                step = await writePoints(ofTalk: sourceID, with: model)
                await pass.save()
            }
            if case .wait(let until, let reason) = step { await wait(until: until, because: reason) }
        }
        pass.problem = nil
    }

    /// Ends early when another talk comes in.
    private func wait(until: Date, because reason: String) async {
        let pass = talkPointsPass
        talkPointsLogger.notice("Writing talks as points waits until \(until, privacy: .public): \(reason, privacy: .public)")
        pass.waitsUntil = until
        pass.problem = reason
        while Date() < until, !pass.looksAgain {
            guard (try? await Task.sleep(for: .seconds(30))) != nil else { break }
        }
        pass.waitsUntil = nil
    }

    /// The free router alone. No backup: the ones chosen for Background cost money.
    nonisolated static func modelForTalkPoints() -> AITaskConfig? {
        guard !AIDataPolicy.hidesTrainingModels else { return nil }
        let route = AITaskModelRoute(provider: .openRouter, model: AIModelDefaults.openRouterFreeRouter)
        var config = AIBackupModels.config(for: route, task: .transcriptFormatting)
        config?.taskLabel = talkPointsLabel
        return config
    }

    /// Whether a talk's words may go to a free model: a public video, and nobody's meeting.
    func canWriteTalkPoints(for article: StudioArticle) -> Bool {
        article.teamID == nil && article.status == .active && article.sourceType != .meeting
            && YouTubeTranscriptService.isYouTubeURL(article.url) && !isSourceHidden(article)
    }

    /// The talk asked for first, or the newest that has slides and no points. `othersAreCut`
    /// when only talks are left whose slides are still being cut out or joined: a part
    /// ends where the slide changes, so those wait.
    private func nextTalkToWrite() async -> (sourceID: String?, othersAreCut: Bool) {
        let pass = talkPointsPass
        while let asked = pass.asked.first {
            if let article = articlesById[asked], canWriteTalkPoints(for: article) { return (asked, false) }
            pass.asked.removeFirst()
        }
        guard Preferences.value(Prefs.Readers.writesTalkPoints) else { return (nil, false) }
        let talks = articles.filter { canWriteTalkPoints(for: $0) }.sorted { $0.dateAdded > $1.dateAdded }.map(\.id)
        do {
            let withoutSlides = Set(try await storage.sourceIDs(talks, withTextLacking: StoredSlideFrames.header))
            let left = try await storage.sourceIDs(talks.filter { !withoutSlides.contains($0) }, withTextLacking: "\n\(TalkPoint.linePrefix)[")
                .filter { id in pass.ledger?.setAside[id].map { Date().timeIntervalSince($0) > Self.triesTalkAgain } ?? true }
            // One whose pictures this Mac does not have keeps the slides it has.
            let capture = automaticSlideCapture
            let cut = Set(try await storage.sourceIDs(left, withTextLacking: SlideDeckCutting.stepsMarker)
                .filter { !capture.uncut.contains($0) && !capture.unjoined.contains($0) })
            return (left.first { !cut.contains($0) }, !cut.isEmpty)
        } catch {
            talkPointsLogger.error("Talks without points could not be listed: \(error.localizedDescription, privacy: .public)")
            return (nil, false)
        }
    }

    private func writePoints(ofTalk sourceID: String, with model: AITaskConfig) async -> TalkPointsStep {
        let pass = talkPointsPass
        guard let article = articlesById[sourceID], let content = await storage.loadSourceContent(sourceID) else {
            return setTalkAside(sourceID, because: "it has no text")
        }
        let parts = await Task.detached(priority: .utility) { TalkPart.parts(of: content) }.value
        guard !parts.isEmpty else { return setTalkAside(sourceID, because: "it has no slides, or a transcript without times") }
        var talk = pass.ledger?.talks[sourceID] ?? TalkPointsLedger.Talk()
        talk.parts = parts.count
        pass.ledger?.talks[sourceID] = talk

        for part in parts {
            while talk.written[part.key] == nil {
                // Between two requests: a talk that came in meanwhile goes first.
                if pass.looksAgain { return .goOn }
                let isAsked = pass.asked.contains(sourceID)
                guard isAsked || Preferences.value(Prefs.Readers.writesTalkPoints) else { return .goOn }
                guard isAsked || pass.requestsToday < TalkPointsPass.requestsPerDay else {
                    return .wait(until: TalkPointsPass.nextDay(), because: "Today's share of the free requests is used.")
                }
                let next = ContinuousClock.now + Self.talkPointsPace
                do {
                    let points = try await Self.points(
                        for: part, of: AIUsageSource(source: article), model: model, aiService: aiService,
                        counting: { await pass.countRequest() }
                    )
                    talk.written[part.key] = TalkPoint.written(points)
                } catch {
                    if AITransientErrorClassifier.isCancellation(error) {
                        // Stopped by the learner under Running in the background: asking on
                        // would only be refused, at once and without end.
                        guard AIInFlightCalls.shared.isStopped(Self.talkPointsLabel) else { return .goOn }
                        return .wait(until: Date().addingTimeInterval(600), because: "The learner stopped this step.")
                    }
                    if let wait = Self.waitAfter(error) { return wait }
                    talk.failures[part.key, default: 0] += 1
                    talkPointsLogger.notice("Part \(part.key, privacy: .public) of \(sourceID, privacy: .public), try \(talk.failures[part.key] ?? 0): \(error.localizedDescription, privacy: .public)")
                    if talk.failures[part.key, default: 0] >= Self.triesPerTalkPart {
                        talk.written[part.key] = TalkPoint.written(part.asSaid)
                        talk.asSaid.insert(part.key)
                    }
                }
                pass.problem = nil
                pass.ledger?.talks[sourceID] = talk
                await pass.save()
                guard (try? await Task.sleep(until: next, clock: .continuous)) != nil else { return .goOn }
            }
        }

        guard talk.asSaid.count * 2 <= parts.count else { return setTalkAside(sourceID, because: "no model wrote it well enough") }
        do {
            let points = try TalkPoint.read(parts.compactMap { talk.written[$0.key] }.joined(separator: "\n"))
            _ = try await saveTalkPoints(points, of: sourceID)
        } catch SlideCuttingError.busy {
            return .wait(until: Date().addingTimeInterval(60), because: "The talk's slides are being cut.")
        } catch {
            return setTalkAside(sourceID, because: error.localizedDescription)
        }
        talkPointsLogger.notice("Wrote \(sourceID, privacy: .public) as points: \(parts.count) part(s), \(talk.asSaid.count) as said, \(talk.failures.values.reduce(0, +)) answer(s) refused")
        pass.ledger?.talks[sourceID] = nil
        pass.asked.removeAll { $0 == sourceID }
        return .goOn
    }

    private func setTalkAside(_ sourceID: String, because reason: String) -> TalkPointsStep {
        talkPointsLogger.notice("Not written as points: \(sourceID, privacy: .public), \(reason, privacy: .public)")
        talkPointsPass.ledger?.setAside[sourceID] = Date()
        talkPointsPass.ledger?.talks[sourceID] = nil
        talkPointsPass.asked.removeAll { $0 == sourceID }
        return .goOn
    }

    /// The wait after a failure that is not the answer's: the limit, the connection, the key.
    /// Nil for one that asking another model may get past.
    private nonisolated static func waitAfter(_ error: Error) -> TalkPointsStep? {
        if AITransientErrorClassifier.isRateLimited(error) {
            return .wait(until: Date().addingTimeInterval(3_600), because: "OpenRouter's limit for free models is reached.")
        }
        let isElsewhere = switch error {
        case is URLError, AIError.serviceUnreachable, AIError.missingAPIKey: true
        case AIError.httpError(let status, _, _): status != 400 && status != 413 && status != 422
        default: false
        }
        return isElsewhere ? .wait(until: Date().addingTimeInterval(900), because: error.localizedDescription) : nil
    }

    private nonisolated static func points(
        for part: TalkPart, of source: AIUsageSource, model: AITaskConfig, aiService: AIService,
        counting count: @escaping @Sendable () async -> Void
    ) async throws -> [TalkPoint] {
        let request = part.request
        let answer = try await AIUsageAttribution.withSource(source) {
            try await AIBackgroundRetry.run(config: model, backups: []) { config in
                await count()
                return try await withDeadline(
                    .seconds(longestTalkPointsAnswer),
                    timeout: AIError.tookTooLong(model: config.model, seconds: longestTalkPointsAnswer)
                ) {
                    try await aiService.call(
                        config: config,
                        system: TalkPart.instructions,
                        user: request,
                        maxTokens: 8_000,
                        temperature: 0.2,
                        // Left to think, a free model does so for ten minutes and more.
                        allowsReasoningInflation: false,
                        disablesReasoning: true,
                        allowsResponseCache: false,
                        validateResponse: { _ = try part.read($0) }
                    )
                }
            }
        }
        return try part.read(answer)
    }
}
