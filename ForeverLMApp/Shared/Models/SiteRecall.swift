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
    func graded(_ figure: SiteRecallFigure, _ grade: SiteRecallGrade, at now: Date, calendar: Calendar = .current) -> SiteRecallState {
        let previous = entries[figure.key]
        let interval = Self.nextInterval(after: previous?.intervalDays, grade: grade)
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
    let artifactID: String
    let title: String
    let page: String
    /// Due today, in page order.
    let figureIDs: [String]
    /// Every figure the page marks.
    let figureCount: Int

    var id: String { artifactID + "#" + page }
}

/// A request to open a site at the page for recalling its due figures; the
/// site's pane loads `url` once and clears it.
struct SiteRecallRequest: Equatable, Sendable {
    let artifactID: String
    let url: URL
    let token = UUID()
}

extension SiteRecallFigures {
    /// The pages of one site folder with figures due on `now`'s day: every
    /// `.html` file but ForeverLM's own `foreverlm/` ones, read for its marked
    /// figures and checked against the site's row.
    static func due(
        artifactID: String,
        title: String,
        siteDirectory: URL,
        state: SiteRecallState,
        at now: Date,
        calendar: Calendar = .current
    ) -> [SiteRecallDue] {
        var result: [SiteRecallDue] = []
        for (page, marked) in figuresByPage(inSite: siteDirectory) {
            let dueIDs = state.due(marked, at: now, calendar: calendar).map(\.id)
            guard !dueIDs.isEmpty else { continue }
            result.append(SiteRecallDue(artifactID: artifactID, title: title, page: page, figureIDs: dueIDs, figureCount: marked.count))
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
    /// every style sheet, script and data file of the site, and each picture
    /// or other file the page or one of those names. A file nothing names
    /// (its address may be put together by a script) counts for every page,
    /// and other pages count only for one that frames them. So a slide whose
    /// picture was replaced has a new digest, and the deck's other slides
    /// keep theirs. Reads the files; call it off the main actor.
    static func contentStamps(inSite siteDirectory: URL, pages: [String]) -> [String: String] {
        guard let walker = FileManager.default.enumerator(atPath: siteDirectory.path) else { return [:] }
        var files: [(path: String, data: Data)] = []
        while let relative = walker.nextObject() as? String {
            if relative.hasPrefix(".") || relative == "foreverlm" || relative.hasPrefix("foreverlm/") {
                walker.skipDescendants()
                continue
            }
            guard walker.fileAttributes?[.type] as? FileAttributeType == .typeRegular,
                  let data = try? Data(contentsOf: siteDirectory.appendingPathComponent(relative), options: .mappedIfSafe) else { continue }
            files.append((relative, data))
        }
        files.sort { $0.path < $1.path }
        func fileExtension(_ path: String) -> String { (path as NSString).pathExtension.lowercased() }
        func text(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }
        let codeExtensions: Set<String> = ["css", "js", "mjs", "json", "svg", "csv", "tsv", "txt", "xml"]
        let html = files.filter { ["html", "htm"].contains(fileExtension($0.path)) }
        let code = files.filter { codeExtensions.contains(fileExtension($0.path)) }
        let htmlTexts = Dictionary(html.map { ($0.path, text($0.data)) }, uniquingKeysWith: { first, _ in first })
        let codeText = code.map { text($0.data) }.joined(separator: "\n")
        func names(_ text: String, _ path: String) -> Bool {
            let name = (path as NSString).lastPathComponent
            if text.contains(name) { return true }
            guard let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed), encoded != name else { return false }
            return text.contains(encoded)
        }
        let digests = Dictionary(files.map { ($0.path, $0.data.sha256Hex) }, uniquingKeysWith: { first, _ in first })
        let codePaths = Set(code.map(\.path))
        let others = files.map(\.path).filter { !codePaths.contains($0) && htmlTexts[$0] == nil }
        let everywhere = codePaths.union(others.filter { path in
            names(codeText, path) || !htmlTexts.values.contains { names($0, path) }
        })
        var stamps: [String: String] = [:]
        for page in Set(pages) {
            guard let pageText = htmlTexts[page] else { continue }
            var used = everywhere.union(others.filter { names(pageText, $0) })
            used.insert(page)
            if ["<iframe", "<object", "<embed"].contains(where: { pageText.contains($0) }) {
                used.formUnion(htmlTexts.keys.filter { names(pageText, $0) })
            }
            stamps[page] = String(used.sorted().map { "\($0):\(digests[$0] ?? "")" }.joined(separator: "\n").sha256Hex.prefix(16))
        }
        return stamps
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
    static func record(artifactID: String, page: String, figureID: String, grade: SiteRecallGrade, at now: Date = Date()) -> Bool {
        guard LocalSiteServing.isFigureID(figureID), let page = SiteFilePath.normalize(page) else { return false }
        let key = Prefs.Families.siteRecall.key(artifactID)
        let figure = SiteRecallFigure(page: page, id: figureID, question: "")
        let next = SiteRecallState(storedValue: Preferences.value(key)).graded(figure, grade, at: now)
        Preferences.set(next.storedValue, for: key)
        return true
    }
}
#endif
