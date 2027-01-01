import Foundation

// MARK: - Reviewing a site as itself
//
// docs/animations-design.md, "Review the page as itself". The product owner
// (2026-12-08), of the walkthroughs and explainers built in Claude or Codex:
// "it shouldn't be forced into a card; basically review can be more
// flexible", then "build the review-as-itself part too", and "i want to create
// a lot more of these kind of things; this helps me learn".
//
// A page marks a figure for recall with an `id` and
// `data-recall="<the question the figure answers>"`. Reviewing the site opens
// the page with only its due figures blacked out (`LocalSiteServing.recallScript`):
// the learner pictures each one, reveals it, and grades it Got it, Partly or
// Missed. Each figure keeps its own schedule here, so a figure missed comes back
// tomorrow while one recalled waits weeks, and the rest of the page reads as
// it is. No card is made and nothing needs a library source: the page is what
// is reviewed.
//
// At first ForeverLM drew nothing over the page ("Not sure you have to like
// block and unblock certain visual things in the app") and each page carried
// its own recall mode. Since 2026-12-18 ForeverLM draws one
// (`LocalSiteServing.recallQuizScript`; "perhaps hiding parts of the image;
// unhiding step by step"): it covers the figures asked for, asks each, and
// posts each grade as a page would (`LocalSiteServing.recallBridgeScript`);
// a page with its own mode keeps it. What ForeverLM adds is the link into
// memory ("we still need some kind of tentacles of such kind of things into
// our memory system"): a schedule per figure, and the sites with figures due
// in Memory's Review, opened with `?recall=<due ids>` so the page knows which
// to hide.
//
// One synced preference row per site, `site.recall.<artifactID>`, holds every
// figure's schedule as JSON text: the learner's own state, following the
// account, never on the site's record (a team's copy of the site carries no
// member's grades), and no schema change. A grade rewrites the row whole, so
// two devices grading the same site at the same moment keep the later write.
// Foundation only.

/// One figure a page marks for recall: the page it is on (its path inside
/// the site), its element id, and the question it answers.
struct SiteRecallFigure: Hashable, Sendable {
    let page: String
    let id: String
    let question: String
    /// False for an element marked `data-canvas` alone: a Canvas card (an
    /// animation, a diagram) that recall never asks about. `question` is then
    /// its caption.
    var recalls: Bool = true

    var key: String { SiteRecallState.entryKey(page: page, figureID: id) }
}

/// The learner's grade for one figure, as the page's buttons send it.
enum SiteRecallGrade: String, Sendable, CaseIterable {
    case got
    case partly
    case missed
}

/// Every figure's schedule on one site.
struct SiteRecallState: Equatable, Sendable {
    /// One figure's schedule.
    struct Entry: Equatable, Sendable {
        /// Days from the last review to the next.
        var intervalDays: Int
        /// The first day the figure is due, as the start of that day.
        var due: Date
        var reviews: Int
        var lapses: Int
        var lastReviewed: Date
        var lastGrade: SiteRecallGrade
    }

    static let preferenceKeyPrefix = Prefs.Families.siteRecall.prefix

    /// By `entryKey(page:figureID:)`.
    private(set) var entries: [String: Entry]

    init(entries: [String: Entry] = [:]) {
        self.entries = entries
    }

    var isEmpty: Bool { entries.isEmpty }

    static func entryKey(page: String, figureID: String) -> String {
        page + "#" + figureID
    }

    // MARK: Scheduling

    /// Whether a figure is to be recalled on `now`'s day. A figure never
    /// reviewed is due: the first review blacks out every figure.
    func isDue(_ figure: SiteRecallFigure, at now: Date, calendar: Calendar = .current) -> Bool {
        guard let entry = entries[figure.key] else { return true }
        return entry.due <= calendar.startOfDay(for: now)
    }

    /// The figures of `figures` due on `now`'s day, in the order given.
    func due(_ figures: [SiteRecallFigure], at now: Date, calendar: Calendar = .current) -> [SiteRecallFigure] {
        figures.filter { isDue($0, at: now, calendar: calendar) }
    }

    /// The first day after today any of `figures` comes due; nil when one is
    /// due now or none has been reviewed.
    func nextDue(among figures: [SiteRecallFigure], at now: Date, calendar: Calendar = .current) -> Date? {
        let today = calendar.startOfDay(for: now)
        var next: Date?
        for figure in figures {
            guard let entry = entries[figure.key], entry.due > today else { return nil }
            next = min(next ?? entry.due, entry.due)
        }
        return next
    }

    /// The schedule after the learner graded `figure` on `now`. Missed comes
    /// back tomorrow; Partly a little later than last time; Got it waits two
    /// and a half times as long as last time, three days the first time.
    /// `rests` is for a slide that need not come back soon: nothing brings it up again for a year,
    /// unless it was on a schedule already.
    func graded(_ figure: SiteRecallFigure, _ grade: SiteRecallGrade, at now: Date, rests: Bool = false, calendar: Calendar = .current) -> SiteRecallState {
        let previous = entries[figure.key]
        let isResting = rests && (previous.map { $0.intervalDays >= Self.restingDays } ?? true)
        let interval = isResting ? Self.restingDays : Self.nextInterval(after: previous?.intervalDays, grade: grade)
        let today = calendar.startOfDay(for: now)
        let due = calendar.date(byAdding: .day, value: interval, to: today) ?? today.addingTimeInterval(Double(interval) * 86_400)
        var next = entries
        next[figure.key] = Entry(
            intervalDays: interval,
            due: due,
            reviews: (previous?.reviews ?? 0) + 1,
            lapses: (previous?.lapses ?? 0) + (grade == .missed ? 1 : 0),
            lastReviewed: now,
            lastGrade: grade
        )
        return SiteRecallState(entries: next)
    }

    /// A memory card's schedule taken over by the slide that asks its point now. What the slide has of its
    /// own, or from another card, is kept: the counts add up and the sooner day wins, so nothing is
    /// asked later than either would have been.
    func carrying(_ schedule: MemorySchedule, lastGrade: SiteRecallGrade, to key: String, calendar: Calendar = .current) -> SiteRecallState {
        guard !schedule.isNew, let last = schedule.lastAttemptAt else { return self }
        let due = calendar.startOfDay(for: schedule.dueAt)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: due).day ?? 1
        var entry = Entry(intervalDays: min(365, max(1, days)), due: due, reviews: schedule.repetitionCount,
                          lapses: schedule.lapseCount, lastReviewed: last, lastGrade: lastGrade)
        if let held = entries[key] { entry = Self.joined(held, entry) }
        var next = entries
        next[key] = entry
        return SiteRecallState(entries: next)
    }

    /// Two schedules of what is now one thing: the counts add up and the sooner day wins.
    private static func joined(_ held: Entry, _ entry: Entry) -> Entry {
        let sooner = held.due <= entry.due ? held : entry, later = held.lastReviewed >= entry.lastReviewed ? held : entry
        return Entry(intervalDays: sooner.intervalDays, due: sooner.due, reviews: held.reviews + entry.reviews,
                     lapses: held.lapses + entry.lapses, lastReviewed: later.lastReviewed, lastGrade: later.lastGrade)
    }

    /// The schedules under new keys, as a talk's slides get when some of them become one
    /// (`SlideDeckCutting.joined`). `keys` gives the new key by the old one; all move at once.
    func moving(_ keys: [String: String]) -> SiteRecallState {
        var next: [String: Entry] = [:]
        for (key, entry) in entries {
            let place = keys[key] ?? key
            next[place] = next[place].map { Self.joined($0, entry) } ?? entry
        }
        return SiteRecallState(entries: next)
    }

    /// How many were graded on `now`'s day, and how many of those for the first time.
    func gradedToday(at now: Date, calendar: Calendar = .current) -> (all: Int, new: Int) {
        let today = entries.filter { !$0.key.contains("<") && calendar.isDate($0.value.lastReviewed, inSameDayAs: now) }
        return (today.count, today.filter { $0.value.reviews == 1 }.count)
    }

    /// Where it is written that a card's schedule was taken over by a slide, so it is counted once. No
    /// page has such a figure, so nothing asks it.
    static func movedKey(cardID: String, slideKey: String) -> String { slideKey + "<" + cardID }

    static let restingDays = 365

    static func nextInterval(after previous: Int?, grade: SiteRecallGrade) -> Int {
        switch grade {
        case .missed:
            return 1
        case .partly:
            guard let previous else { return 1 }
            return max(1, Int((Double(previous) * 1.2).rounded()))
        case .got:
            guard let previous else { return 3 }
            return min(365, max(3, Int((Double(previous) * 2.5).rounded())))
        }
    }

    // MARK: The preference row

    static func key(artifactID: String) -> String {
        preferenceKeyPrefix + artifactID
    }

    static func artifactID(fromKey key: String) -> String? {
        guard key.hasPrefix(preferenceKeyPrefix) else { return nil }
        let id = String(key.dropFirst(preferenceKeyPrefix.count))
        return id.isEmpty ? nil : id
    }

    /// The row's text: `{"<page>#<id>": {"interval", "due", "reviews",
    /// "lapses", "last", "grade"}}`, dates as whole seconds since 1970, keys
    /// sorted so a re-save is no change; nil when nothing has been graded,
    /// which is the row's absence.
    var storedValue: String? {
        guard !entries.isEmpty else { return nil }
        var object: [String: Any] = [:]
        for (key, entry) in entries {
            object[key] = [
                "interval": entry.intervalDays,
                "due": Int(entry.due.timeIntervalSince1970),
                "reviews": entry.reviews,
                "lapses": entry.lapses,
                "last": Int(entry.lastReviewed.timeIntervalSince1970),
                "grade": entry.lastGrade.rawValue,
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// The schedules a row's value holds. An entry this build cannot read is
    /// left out, which makes that figure due again: asking once more is the
    /// harmless way to be wrong.
    init(storedValue: Any?) {
        guard let text = storedValue as? String,
              let data = text.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            self.init()
            return
        }
        var entries: [String: Entry] = [:]
        for (key, value) in object {
            guard let fields = value as? [String: Any],
                  let interval = (fields["interval"] as? NSNumber)?.intValue,
                  let due = (fields["due"] as? NSNumber)?.doubleValue,
                  let last = (fields["last"] as? NSNumber)?.doubleValue,
                  let grade = (fields["grade"] as? String).flatMap(SiteRecallGrade.init(rawValue:)) else { continue }
            entries[key] = Entry(
                intervalDays: interval,
                due: Date(timeIntervalSince1970: due),
                reviews: (fields["reviews"] as? NSNumber)?.intValue ?? 0,
                lapses: (fields["lapses"] as? NSNumber)?.intValue ?? 0,
                lastReviewed: Date(timeIntervalSince1970: last),
                lastGrade: grade
            )
        }
        self.init(entries: entries)
    }
}

// MARK: - The figures a page marks

enum SiteRecallFigures {
    /// The figures one page's HTML marks for recall, in page order: every
    /// element carrying `data-recall` and an id (`id`, or `data-recall-id`)
    /// that `LocalSiteServing.isFigureID` accepts. A figure with an empty
    /// question asks what it shows. An id marked twice counts once.
    ///
    /// With `canvasMarks`, also every element carrying `data-canvas` and an
    /// id: something the site shows that belongs on the Canvas but is no
    /// recall question (an animation, a diagram to step through), its
    /// caption the attribute's value, or its id in words when empty. An
    /// element marked both ways is a recall figure.
    static func figures(inHTML html: String, page: String, canvasMarks: Bool = false) -> [SiteRecallFigure] {
        let marks = canvasMarks ? #"data-(?:recall\s*=|canvas\b)"# : #"data-recall\s*="#
        guard let tag = try? NSRegularExpression(pattern: #"<[A-Za-z][A-Za-z0-9-]*\s[^>]*\b"# + marks + #"[^>]*>"#) else { return [] }
        let text = html as NSString
        var seen = Set<String>()
        var figures: [SiteRecallFigure] = []
        for match in tag.matches(in: html, range: NSRange(location: 0, length: text.length)) {
            let element = text.substring(with: match.range)
            guard let id = attribute("id", in: element) ?? attribute("data-recall-id", in: element),
                  LocalSiteServing.isFigureID(id), seen.insert(id).inserted else { continue }
            if let recall = attribute("data-recall", in: element) {
                let question = oneLine(decodeEntities(recall))
                figures.append(SiteRecallFigure(page: page, id: id, question: question.isEmpty ? defaultQuestion : question))
            } else {
                let caption = oneLine(decodeEntities(attribute("data-canvas", in: element) ?? ""))
                figures.append(SiteRecallFigure(page: page, id: id, question: caption.isEmpty ? words(ofID: id) : caption, recalls: false))
            }
        }
        return figures
    }

    private static func oneLine(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// An id as words, for a `data-canvas` element with no caption:
    /// `krebs-cycle_flow` reads "Krebs cycle flow".
    static func words(ofID id: String) -> String {
        let spaced = id.replacingOccurrences(of: #"[-_]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"([a-z])([A-Z])"#, with: "$1 $2", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    static let defaultQuestion = "What does this figure show?"

    /// One quoted attribute's value in a start tag; nil when the tag has none.
    static func attribute(_ name: String, in element: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        guard let pattern = try? NSRegularExpression(pattern: #"(?:^|\s)"# + escaped + #"\s*=\s*(?:"([^"]*)"|'([^']*)')"#) else { return nil }
        let text = element as NSString
        guard let match = pattern.firstMatch(in: element, range: NSRange(location: 0, length: text.length)) else { return nil }
        for group in 1...2 where match.range(at: group).location != NSNotFound {
            return text.substring(with: match.range(at: group))
        }
        return nil
    }

    /// The few entities a question is likely to carry.
    static func decodeEntities(_ text: String) -> String {
        var out = text
        for (entity, character) in [("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&amp;", "&")] {
            out = out.replacingOccurrences(of: entity, with: character)
        }
        return out
    }

    /// The page to open for recalling `figures` of one page: the site's
    /// address at that page, asking for those figures by id
    /// (`LocalSiteServing.recallQueryName`).
    static func recallURL(artifactID: String, page: String, figureIDs: [String]) -> URL? {
        guard var components = URLComponents(string: "\(LocalSiteServing.scheme)://\(artifactID.lowercased())/") else { return nil }
        components.path = "/" + page
        components.queryItems = [URLQueryItem(name: LocalSiteServing.recallQueryName, value: figureIDs.joined(separator: ","))]
        return components.url
    }
}

// MARK: - What Memory's Review shows

/// One page of a site with figures due today.
struct SiteRecallDue: Identifiable, Equatable, Sendable {
    /// How it is reviewed: on the page with its figures covered, or explained (`SlideReview`), as a
    /// story's cards and lines, or as slides that were explained from a canvas.
    /// `set` is a deck or a talk the learner has begun to explain (`SlideSet`): `artifactID` is its id.
    enum Kind: String, Sendable { case page, story, slides, set }

    let artifactID: String
    let title: String
    let page: String
    /// Due today, in page order.
    let figureIDs: [String]
    /// Every figure the page marks.
    let figureCount: Int
    var kind = Kind.page

    var id: String { artifactID + "#" + page + "#" + kind.rawValue }

    /// Of a story or slides: what waits, and how many were explained today, for the first time too
    /// (`SlideReview.today`).
    var waiting: [SlideReview.Waiting] = []
    var explainedToday = 0
    var introducedToday = 0

    func with(figureIDs: [String]) -> SiteRecallDue {
        SiteRecallDue(artifactID: artifactID, title: title, page: page, figureIDs: figureIDs, figureCount: figureCount, kind: kind)
    }
}

/// A request to open a site at the page for recalling its due figures; the
/// site's pane loads `url` once and clears it.
struct SiteRecallRequest: Equatable, Sendable {
    let artifactID: String
    let url: URL
    var kind = SiteRecallDue.Kind.page
    /// The Studio window it opens in, whose page alone takes it.
    var windowID: UUID? = nil
    let token = UUID()
}

extension SiteRecallFigures {
    /// The pages of one site folder with figures due on `now`'s day: every
    /// `.html` file but ForeverLM's own `foreverlm/` ones, read for its marked
    /// figures and checked against the site's row. A story's cards are explained rather than
    /// uncovered (`SlideReview.due`), and so is a slide marked for the canvas alone, once it was.
    /// `isSlide` is for a slide of the library's own (`Slide`), which is always explained; `sourceIDs`
    /// are what it is about, so slides never explained come newest source first.
    static func due(
        artifactID: String,
        title: String,
        siteDirectory: URL,
        state: SiteRecallState,
        isSlide: Bool = false,
        sourceIDs: [String] = [],
        at now: Date,
        calendar: Calendar = .current
    ) -> [SiteRecallDue] {
        var result: [SiteRecallDue] = []
        let story = FileManager.default.contents(atPath: siteDirectory.appendingPathComponent(ConceptStory.fileName).path)
            .flatMap { try? ConceptStory.decoded($0) }.map(ConceptStoryMap.init)
        if let story {
            if let waiting = SlideReview.waiting(in: story, artifactID: artifactID, title: title, state: state, at: now, calendar: calendar) {
                result.append(waiting)
            }
        }
        for (page, figures) in figuresByPage(inSite: siteDirectory, canvasMarks: true) {
            func explained(_ ids: [String], of count: Int) -> SiteRecallDue {
                var due = SiteRecallDue(artifactID: artifactID, title: title, page: page, figureIDs: ids, figureCount: count, kind: .slides)
                due.waiting = ids.map {
                    SlideReview.Waiting(scheduleID: $0, due: state.entries[SiteRecallState.entryKey(page: page, figureID: $0)]?.due, sourceIDs: sourceIDs)
                }
                return due
            }
            let own = figures.filter { page != SiteFilePath.entryFile || story?[$0.id] == nil }
            let marked = own.filter(\.recalls)
            let dueIDs = state.due(marked, at: now, calendar: calendar).map(\.id)
            if !dueIDs.isEmpty {
                result.append(isSlide
                    ? explained(dueIDs, of: marked.count)
                    : SiteRecallDue(artifactID: artifactID, title: title, page: page, figureIDs: dueIDs, figureCount: marked.count))
            }
            let slides = own.filter { !$0.recalls && state.entries[$0.key] != nil }
            let dueSlides = state.due(slides, at: now, calendar: calendar).map(\.id)
            if !dueSlides.isEmpty { result.append(explained(dueSlides, of: slides.count)) }
        }
        // What was explained today counts toward the day's slides, wherever it was. A story counts its own.
        let today = isSlide && story == nil ? state.gradedToday(at: now, calendar: calendar) : (all: 0, new: 0)
        if today.all > 0 {
            if result.isEmpty {
                result.append(SiteRecallDue(artifactID: artifactID, title: title, page: SiteFilePath.entryFile, figureIDs: [], figureCount: 0, kind: .slides))
            }
            result[0].explainedToday = today.all
            result[0].introducedToday = today.new
        }
        return result
    }

    /// Every page of one site folder that marks figures, in path order, with
    /// its figures in page order: every `.html` file but ForeverLM's own
    /// `foreverlm/` ones and hidden ones. With `canvasMarks`, `data-canvas`
    /// elements too (`figures(inHTML:page:canvasMarks:)`). Reads the files;
    /// call it off the main actor.
    static func figuresByPage(inSite siteDirectory: URL, canvasMarks: Bool = false) -> [(page: String, figures: [SiteRecallFigure])] {
        guard let walker = FileManager.default.enumerator(atPath: siteDirectory.path) else { return [] }
        var pages: [String] = []
        while let relative = walker.nextObject() as? String {
            if relative.hasPrefix(".") || relative == "foreverlm" || relative.hasPrefix("foreverlm/") {
                walker.skipDescendants()
                continue
            }
            if relative.lowercased().hasSuffix(".html") { pages.append(relative) }
        }
        var result: [(page: String, figures: [SiteRecallFigure])] = []
        // The start page first, as a reader meets the site.
        for page in pages.sorted(by: { ($0 == SiteFilePath.entryFile ? 0 : 1, $0) < ($1 == SiteFilePath.entryFile ? 0 : 1, $1) }) {
            guard let data = FileManager.default.contents(atPath: siteDirectory.appendingPathComponent(page).path),
                  let html = String(data: data, encoding: .utf8) else { continue }
            let marked = figures(inHTML: html, page: page, canvasMarks: canvasMarks)
            if !marked.isEmpty { result.append((page, marked)) }
        }
        return result
    }

    /// For each of `pages`, a digest of the files it is drawn from: the page,
    /// each style sheet, script, data file and picture it names, and what
    /// those name in turn; a page it frames counts with its own files. A file
    /// no page leads to (its address may be put together by a script) counts
    /// for every page. So a slide whose picture or script was changed has a
    /// new digest, and the deck's other slides keep theirs. The files are read
    /// once for a save, however many pages ask (`SiteContentStampCache`); call
    /// it off the main actor.
    static func contentStamps(inSite siteDirectory: URL, pages: [String]) -> [String: String] {
        let stamps = SiteContentStampCache.shared.stamps(ofSite: siteDirectory)
        return stamps.filter { pages.contains($0.key) }
    }

    /// The site's own files as paths inside it, in path order, each with what
    /// a save of it changes: its size, its date and its number on the disk.
    fileprivate static func siteFiles(in siteDirectory: URL) -> [(path: String, state: String)] {
        guard let walker = FileManager.default.enumerator(atPath: siteDirectory.path) else { return [] }
        var files: [(path: String, state: String)] = []
        while let relative = walker.nextObject() as? String {
            if relative.hasPrefix(".") || relative == "foreverlm" || relative.hasPrefix("foreverlm/") {
                walker.skipDescendants()
                continue
            }
            guard let attributes = walker.fileAttributes, attributes[.type] as? FileAttributeType == .typeRegular else { continue }
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            let saved = (attributes[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
            let number = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
            files.append((relative, "\(size):\(saved):\(number)"))
        }
        return files.sorted { $0.path < $1.path }
    }

    /// The stamps of every page of the site, from the files at `paths`.
    fileprivate static func readContentStamps(inSite siteDirectory: URL, paths: [String]) -> [String: String] {
        let files: [(path: String, data: Data)] = paths.compactMap { path in
            (try? Data(contentsOf: siteDirectory.appendingPathComponent(path), options: .mappedIfSafe)).map { (path, $0) }
        }
        let use = SiteFileUse(files: files)
        let digests = Dictionary(files.map { ($0.path, $0.data.sha256Hex) }, uniquingKeysWith: { first, _ in first })
        return use.usedByPage.mapValues { used in
            String(used.union(use.usedByNoPage).sorted().map { "\($0):\(digests[$0] ?? "")" }.joined(separator: "\n").sha256Hex.prefix(16))
        }
    }
}

/// Which files of a site each of its pages is drawn from: the page, each style
/// sheet, script, data file and picture it names, and what those name in turn; a
/// page it frames counts with its own files.
struct SiteFileUse: Sendable {
    /// For each page, every file it is drawn from, itself included.
    let usedByPage: [String: Set<String>]
    /// The files no page leads to: an address may be put together by a script.
    let usedByNoPage: Set<String>
    private let parts: [String]
    private let pages: [String]
    /// What each file names, and how each file's name may be written.
    private let names: [String: [String]]
    private let writtenAs: [String: [Data]]

    private static let frames = ["<iframe", "<object", "<embed"].map { Data($0.utf8) }

    init(files: [(path: String, data: Data)]) {
        func fileExtension(_ path: String) -> String { (path as NSString).pathExtension.lowercased() }
        let codeExtensions: Set<String> = ["css", "js", "mjs", "json", "svg", "csv", "tsv", "txt", "xml"]
        let html = files.filter { ["html", "htm"].contains(fileExtension($0.path)) }
        let code = files.filter { codeExtensions.contains(fileExtension($0.path)) }
        let htmlPaths = html.map(\.path)
        let pageSet = Set(htmlPaths)
        let parts = files.map(\.path).filter { !pageSet.contains($0) }
        let writtenAs = Dictionary(
            files.map { ($0.path, Self.spellings(ofFileNamed: ($0.path as NSString).lastPathComponent)) }, uniquingKeysWith: { first, _ in first }
        )
        var names: [String: [String]] = [:]
        for file in code { names[file.path] = Self.named(in: file.data, among: parts, writtenAs: writtenAs) }
        for page in html { names[page.path] = Self.named(byPage: page.data, parts: parts, pages: htmlPaths, writtenAs: writtenAs) }
        let usedByPage = Dictionary(
            htmlPaths.map { ($0, Self.reached(from: [$0], names: names)) }, uniquingKeysWith: { first, _ in first }
        )
        self.usedByPage = usedByPage
        usedByNoPage = Set(parts).subtracting(usedByPage.values.joined())
        self.parts = parts
        pages = htmlPaths
        self.names = names
        self.writtenAs = writtenAs
    }

    /// The files `page` is drawn from when it holds `text` instead.
    func files(fromPage page: String, holding text: Data) -> Set<String> {
        Self.reached(from: Self.named(byPage: text, parts: parts, pages: pages.filter { $0 != page }, writtenAs: writtenAs), names: names)
    }

    /// The pages `page` names and does not frame, when it holds `text`.
    func pagesLinked(from page: String, holding text: Data) -> [String] {
        Set(Self.named(in: text, among: pages, writtenAs: writtenAs)).subtracting(files(fromPage: page, holding: text)).sorted()
    }

    /// Whether a script in `texts` may put this file's name together: one of
    /// them ends a piece of text with the name's start (`"fig-" + n`,
    /// `` `fig-${n}.jpg` ``) or begins one with its end (`name + ".jpg"`).
    static func mayBuild(_ path: String, in texts: [Data]) -> Bool {
        var pieces: [Data] = []
        for name in Set([path, (path as NSString).lastPathComponent]) {
            let letters = Array(name)
            guard letters.count > 3 else { continue }
            for end in 3..<letters.count where !letters[end - 1].isLetter || letters[end].isNumber || letters[end] == "." {
                let start = String(letters[..<end])
                pieces += ["'", "\"", "`", "${"].map { Data((start + $0).utf8) }
            }
            guard let dot = letters.lastIndex(of: "."), dot > 0 else { continue }
            for start in 1...dot {
                let rest = String(letters[start...])
                pieces += ["'", "\"", "`", "}"].map { Data(($0 + rest).utf8) }
            }
        }
        return texts.contains { text in pieces.contains { text.holds($0) } }
    }

    private static func reached(from start: [String], names: [String: [String]]) -> Set<String> {
        var reached = Set(start), next = start
        while let file = next.popLast() {
            for name in names[file] ?? [] where reached.insert(name).inserted { next.append(name) }
        }
        return reached
    }

    private static func named(byPage text: Data, parts: [String], pages: [String], writtenAs: [String: [Data]]) -> [String] {
        named(in: text, among: parts, writtenAs: writtenAs)
            + (frames.contains { text.holds($0) } ? named(in: text, among: pages, writtenAs: writtenAs) : [])
    }

    private static func named(in text: Data, among paths: [String], writtenAs: [String: [Data]]) -> [String] {
        paths.filter { path in (writtenAs[path] ?? []).contains { text.holds($0) } }
    }

    /// How a page may write a file's name, as bytes: as it is, with its accents
    /// composed or apart, and each of those percent-encoded.
    private static func spellings(ofFileNamed name: String) -> [Data] {
        var spellings: [Data] = []
        for form in [name, name.precomposedStringWithCanonicalMapping, name.decomposedStringWithCanonicalMapping] {
            for spelling in [form, form.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? form] {
                let bytes = Data(spelling.utf8)
                if !spellings.contains(bytes) { spellings.append(bytes) }
            }
        }
        return spellings
    }
}

/// Each site's page stamps, read again only when one of its files was saved.
/// The Canvas asks after every photograph whether its page was saved
/// meanwhile, and each answer read and searched the whole site: a save of a
/// deck of 74 pages kept three cores busy for five minutes (measured
/// 2026-12-28).
private final class SiteContentStampCache: @unchecked Sendable {
    static let shared = SiteContentStampCache()

    /// Held while a site is read, so pages asking together share one read.
    private let lock = AppLock()
    private var sites: [String: (state: [String], stamps: [String: String])] = [:]

    func stamps(ofSite siteDirectory: URL) -> [String: String] {
        lock.lock()
        defer { lock.unlock() }
        // Looked at before they are read: a save meanwhile shows next time.
        let files = SiteRecallFigures.siteFiles(in: siteDirectory)
        let state = files.map { "\($0.path)|\($0.state)" }
        let key = siteDirectory.path
        if let known = sites[key], known.state == state { return known.stamps }
        guard !files.isEmpty else {
            sites[key] = nil
            return [:]
        }
        let stamps = SiteRecallFigures.readContentStamps(inSite: siteDirectory, paths: files.map(\.path))
        sites[key] = (state, stamps)
        return stamps
    }
}

private extension Data {
    /// Whether `bytes` are in it, compared as they are: a string's own search
    /// goes character by character, some hundred times slower on a page.
    func holds(_ bytes: Data) -> Bool {
        guard !bytes.isEmpty, count >= bytes.count else { return false }
        return withUnsafeBytes { text in
            bytes.withUnsafeBytes { wanted in
                guard let start = text.baseAddress, let word = wanted.baseAddress else { return false }
                return memmem(start, text.count, word, wanted.count) != nil
            }
        }
    }
}

// MARK: - Recording a grade

#if os(macOS)
extension SiteRecallState {
    /// Records one figure's grade in the site's synced row
    /// (`site.recall.<artifactID>`), the same row on every device. False when
    /// the figure id or page is not one a page may name. The iPhone writes
    /// the same row through its own store (`MobileConceptCardPage`).
    @discardableResult
    static func record(artifactID: String, page: String, figureID: String, grade: SiteRecallGrade, rests: Bool = false, at now: Date = Date()) -> Bool {
        guard LocalSiteServing.isFigureID(figureID), let page = SiteFilePath.normalize(page) else { return false }
        let key = Prefs.Families.siteRecall.key(artifactID)
        let figure = SiteRecallFigure(page: page, id: figureID, question: "")
        let next = SiteRecallState(storedValue: Preferences.value(key)).graded(figure, grade, at: now, rests: rests)
        Preferences.set(next.storedValue, for: key)
        return true
    }
}
#endif
