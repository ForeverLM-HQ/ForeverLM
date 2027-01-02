import Foundation
import OSLog
import os
#if canImport(PDFKit)
import PDFKit
#endif

private let referenceLinkLogger = Logger(subsystem: "com.foreverlm", category: "PaperReferenceLinks")

/// A catalog's answer, with "no such record" told apart from "could not ask": the first is
/// settled and recorded, the second leaves the entry to be asked again.
enum ReferenceCatalogAnswer<Value: Sendable>: Sendable {
    case answered(Value)
    case unavailable(String)
}

/// The free catalogs a reference entry is matched against. Injected so a test feeds canned
/// answers and never reaches the network.
struct PaperReferenceCatalogs: Sendable {
    /// The record Crossref holds for a DOI; `.answered(nil)` when it holds none.
    var recordForDOI: @Sendable (String) async -> ReferenceCatalogAnswer<SlideCitationService.ResolvedPaper?>
    /// Crossref's best matches for a whole reference entry.
    var crossrefCandidates: @Sendable (String) async -> ReferenceCatalogAnswer<[SlideCitationService.ResolvedPaper]>
    /// Crossref's best matches for the title the entry prints, asked only when the whole-entry
    /// search held no accepted record. A bibliographic query ranks commentaries and preprints
    /// above the paper; a title query finds the paper.
    var crossrefTitleCandidates: @Sendable (String) async -> ReferenceCatalogAnswer<[SlideCitationService.ResolvedPaper]> = { _ in .answered([]) }
    /// OpenAlex's best matches for the entry's printed title (its search reads titles and
    /// abstracts, so a whole entry, authors and pages and all, finds nothing), asked only when
    /// Crossref and PubMed held no accepted record.
    var openAlexCandidates: @Sendable (String) async -> ReferenceCatalogAnswer<[SlideCitationService.ResolvedPaper]>
    /// PubMed's citation matcher for the journal, year, volume, page and author the entry
    /// prints, asked when Crossref held no accepted record. A record with no DOI
    /// links to its PubMed page.
    var pubmedCitation: @Sendable (String) async -> ReferenceCatalogAnswer<[SlideCitationService.ResolvedPaper]> = { _ in .answered([]) }
    /// The reference list the publisher deposited with Crossref for a paper's own DOI, asked only
    /// when the PDF's list can't be read; empty when it deposited none.
    var depositedReferences: @Sendable (String) async -> ReferenceCatalogAnswer<[DepositedReference]> = { _ in .answered([]) }

    /// Whether the one catalog that allows so many searches a day (OpenAlex) has none left today.
    var dailySearchesAreSpent: @Sendable () -> Bool = { false }

    static let live = PaperReferenceCatalogs(
        recordForDOI: { await ReferenceCatalogClient.record(forDOI: $0) },
        crossrefCandidates: { await ReferenceCatalogClient.crossrefCandidates(forEntry: $0) },
        crossrefTitleCandidates: { await ReferenceCatalogClient.crossrefTitleCandidates(forTitle: $0) },
        openAlexCandidates: { await ReferenceCatalogClient.openAlexCandidates(forEntry: $0) },
        pubmedCitation: { await ReferenceCatalogClient.pubmedCitation(forEntry: $0) },
        depositedReferences: { await ReferenceCatalogClient.depositedReferences(forDOI: $0) },
        dailySearchesAreSpent: { OpenAlexAllowance.isSpent() }
    )
}

/// OpenAlex's free searches for the day, about a hundred without a key. Once it refuses one (HTTP
/// 429) it is not asked again until the time it names: every request until then is refused too,
/// and each refusal cost a paper one of its attempts (2027-01-02: 311 in half an hour).
enum OpenAlexAllowance {
    private static let refusedUntil = OSAllocatedUnfairLock<Date?>(initialState: nil)

    static func isSpent(now: Date = Date()) -> Bool {
        refusedUntil.withLock { $0.map { now < $0 } ?? false }
    }

    static func noteRefusal(resetHeader: String?, now: Date = Date()) {
        let until = now.addingTimeInterval(wait(resetHeader: resetHeader))
        refusedUntil.withLock { $0 = until }
    }

    /// The seconds `X-RateLimit-Reset` gives, a minute past it and never over a day; an hour when
    /// it says nothing.
    static func wait(resetHeader: String?) -> TimeInterval {
        guard let seconds = resetHeader.flatMap(Double.init), seconds.isFinite, seconds >= 0 else { return 3_600 }
        return min(seconds, 86_400) + 60
    }
}

/// The requests behind `PaperReferenceCatalogs.live`: Crossref and OpenAlex, both free and
/// keyless, asked politely (a contact address in the User-Agent, which both give a better rate
/// to) and one at a time through a pacer, since a library's backlog is thousands of entries.
enum ReferenceCatalogClient {
    /// Crossref has a queue of its own (`CrossrefQueue`). OpenAlex's anonymous search rate-limited
    /// every request when tried (`LiteratureSearch`), so it is asked sparingly and
    /// a 429 from it is an unanswered question, never a "no match".
    private static let openAlexInterval: TimeInterval = 0.35
    private static let workFields = "DOI,title,container-title,short-container-title,issued,author,volume,page,article-number"

    private actor Pacer {
        private var next = Date.distantPast
        func wait(interval: TimeInterval) async {
            let now = Date()
            let start = max(now, next)
            next = start.addingTimeInterval(interval)
            let delay = start.timeIntervalSince(now)
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
        }
    }
    private static let openAlexPacer = Pacer()
    /// NCBI asks for no more than three requests a second without a key.
    private static let pubmedInterval: TimeInterval = 0.35
    private static let pubmedPacer = Pacer()

    static func record(forDOI doi: String) async -> ReferenceCatalogAnswer<SlideCitationService.ResolvedPaper?> {
        switch await work(forDOI: doi) {
        case .unavailable(let reason): return .unavailable(reason)
        case .answered(let work): return .answered(work.message.flatMap(SlideCitationService.parseCrossrefItem))
        }
    }

    static func depositedReferences(forDOI doi: String) async -> ReferenceCatalogAnswer<[DepositedReference]> {
        switch await work(forDOI: doi) {
        case .unavailable(let reason): return .unavailable(reason)
        case .answered(let work): return .answered(work.message.map(DepositedReferenceList.parse) ?? [])
        }
    }

    /// Crossref's record of a DOI as it sent it. A JSON object is not `Sendable`, and this one is
    /// only read.
    private struct Work: @unchecked Sendable {
        let message: [String: Any]?
    }

    private static func work(forDOI doi: String) async -> ReferenceCatalogAnswer<Work> {
        guard let encoded = doi.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.crossref.org/works/\(encoded)") else {
            return .answered(Work(message: nil))
        }
        switch await fetch(url) {
        case .failure(let reason):
            return .unavailable(reason)
        case .success(let status, let data, _):
            if status == 404 { return .answered(Work(message: nil)) }
            guard (200...299).contains(status) else { return .unavailable("Crossref answered HTTP \(status)") }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let message = json["message"] as? [String: Any] else {
                return .unavailable("Crossref answered with something that is not a record")
            }
            return .answered(Work(message: message))
        }
    }

    static func crossrefCandidates(forEntry text: String) async -> ReferenceCatalogAnswer<[SlideCitationService.ResolvedPaper]> {
        guard var components = URLComponents(string: "https://api.crossref.org/works") else { return .answered([]) }
        components.queryItems = [
            URLQueryItem(name: "query.bibliographic", value: text),
            URLQueryItem(name: "rows", value: "5"),
            URLQueryItem(name: "select", value: workFields),
        ]
        guard let url = components.url else { return .answered([]) }
        switch await fetch(url) {
        case .failure(let reason):
            return .unavailable(reason)
        case .success(let status, let data, _):
            guard (200...299).contains(status) else { return .unavailable("Crossref answered HTTP \(status)") }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let message = json["message"] as? [String: Any],
                  let items = message["items"] as? [[String: Any]] else {
                return .unavailable("Crossref answered with something that is not a search result")
            }
            return .answered(items.compactMap(SlideCitationService.parseCrossrefItem))
        }
    }

    static func crossrefTitleCandidates(forTitle title: String) async -> ReferenceCatalogAnswer<[SlideCitationService.ResolvedPaper]> {
        guard var components = URLComponents(string: "https://api.crossref.org/works") else { return .answered([]) }
        components.queryItems = [
            URLQueryItem(name: "query.title", value: title),
            URLQueryItem(name: "rows", value: "5"),
            URLQueryItem(name: "select", value: workFields),
        ]
        guard let url = components.url else { return .answered([]) }
        switch await fetch(url) {
        case .failure(let reason):
            return .unavailable(reason)
        case .success(let status, let data, _):
            guard (200...299).contains(status) else { return .unavailable("Crossref answered HTTP \(status)") }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let message = json["message"] as? [String: Any],
                  let items = message["items"] as? [[String: Any]] else {
                return .unavailable("Crossref answered with something that is not a search result")
            }
            return .answered(items.compactMap(SlideCitationService.parseCrossrefItem))
        }
    }

    static func openAlexCandidates(forEntry text: String) async -> ReferenceCatalogAnswer<[SlideCitationService.ResolvedPaper]> {
        guard var components = URLComponents(string: "https://api.openalex.org/works") else { return .answered([]) }
        components.queryItems = [
            URLQueryItem(name: "search", value: text),
            URLQueryItem(name: "per-page", value: "5"),
            URLQueryItem(name: "mailto", value: "support@foreverlm.com"),
        ]
        guard let url = components.url else { return .answered([]) }
        await openAlexPacer.wait(interval: openAlexInterval)
        if OpenAlexAllowance.isSpent() { return .unavailable("OpenAlex has no free searches left today") }
        switch await fetch(url) {
        case .failure(let reason):
            return .unavailable(reason)
        case .success(let status, let data, let reset):
            if status == 429 { OpenAlexAllowance.noteRefusal(resetHeader: reset) }
            guard (200...299).contains(status) else { return .unavailable("OpenAlex answered HTTP \(status)") }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]] else {
                return .unavailable("OpenAlex answered with something that is not a search result")
            }
            return .answered(results.compactMap(parseOpenAlexReferenceWork))
        }
    }

    /// PubMed's citation matcher, then the record it named. An entry that does not print the
    /// journal, year, volume, page and first author is answered with nothing: the matcher
    /// cannot be asked. A matcher or PubMed that does not answer is unavailable, never "no match".
    static func pubmedCitation(forEntry text: String) async -> ReferenceCatalogAnswer<[SlideCitationService.ResolvedPaper]> {
        guard let citation = PaperReferenceIdentity.pubmedCitation(in: text) else { return .answered([]) }
        await pubmedPacer.wait(interval: pubmedInterval)
        let bdata = [citation.journal, citation.year, citation.volume, citation.page, citation.author, "ref"]
            .joined(separator: "|") + "|"
        guard var components = URLComponents(string: "https://eutils.ncbi.nlm.nih.gov/entrez/eutils/ecitmatch.cgi") else {
            return .answered([])
        }
        components.queryItems = [
            URLQueryItem(name: "db", value: "pubmed"),
            URLQueryItem(name: "rettype", value: "xml"),
            URLQueryItem(name: "bdata", value: bdata),
            URLQueryItem(name: "tool", value: "ForeverLM"),
            URLQueryItem(name: "email", value: "support@foreverlm.com"),
        ]
        guard let url = components.url else { return .answered([]) }
        switch await fetch(url) {
        case .failure(let reason):
            return .unavailable(reason)
        case .success(let status, let data, _):
            guard (200...299).contains(status) else { return .unavailable("PubMed answered HTTP \(status)") }
            guard let body = String(data: data, encoding: .utf8) else {
                return .unavailable("PubMed answered with something that is not a citation match")
            }
            guard let pmid = parseECitMatch(body) else { return .answered([]) }
            return await pubmedRecord(pmid: pmid)
        }
    }

    /// The PubMed id an ecitmatch answer names, or nil when it found none.
    static func parseECitMatch(_ body: String) -> String? {
        for line in body.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard let last = parts.last?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !last.isEmpty, last != "NOT_FOUND", last.allSatisfy(\.isNumber) else { continue }
            return last
        }
        return nil
    }

    static func pubmedRecord(pmid: String) async -> ReferenceCatalogAnswer<[SlideCitationService.ResolvedPaper]> {
        await pubmedPacer.wait(interval: pubmedInterval)
        guard var components = URLComponents(string: "https://eutils.ncbi.nlm.nih.gov/entrez/eutils/esummary.fcgi") else {
            return .answered([])
        }
        components.queryItems = [
            URLQueryItem(name: "db", value: "pubmed"),
            URLQueryItem(name: "id", value: pmid),
            URLQueryItem(name: "retmode", value: "json"),
            URLQueryItem(name: "tool", value: "ForeverLM"),
            URLQueryItem(name: "email", value: "support@foreverlm.com"),
        ]
        guard let url = components.url else { return .answered([]) }
        switch await fetch(url) {
        case .failure(let reason):
            return .unavailable(reason)
        case .success(let status, let data, _):
            guard (200...299).contains(status) else { return .unavailable("PubMed answered HTTP \(status)") }
            guard let record = parsePubMedSummary(data, pmid: pmid) else {
                return .unavailable("PubMed answered with something that is not a record")
            }
            return .answered([record])
        }
    }

    /// A PubMed esummary record as a catalog record a reference entry can name.
    static func parsePubMedSummary(_ data: Data, pmid: String) -> SlideCitationService.ResolvedPaper? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = json["result"] as? [String: Any],
              let item = result[pmid] as? [String: Any],
              let title = item["title"] as? String, !title.isEmpty else { return nil }
        let authors = (item["authors"] as? [[String: Any]])?
            .compactMap { $0["name"] as? String }
            .joined(separator: "; ")
        let year = (item["pubdate"] as? String).flatMap { text -> String? in
            let digits = text.prefix(4)
            return digits.count == 4 && digits.allSatisfy(\.isNumber) ? String(digits) : nil
        }
        let pages = item["pages"] as? String
        let firstPage = pages?.split(whereSeparator: { "-–—".contains($0) }).first.map(String.init)
        let doi = (item["articleids"] as? [[String: Any]])?
            .first { ($0["idtype"] as? String)?.lowercased() == "doi" }
            .flatMap { $0["value"] as? String }
            .flatMap(PaperReferenceIdentity.normalizedDOI)
        return SlideCitationService.ResolvedPaper(
            doi: doi ?? "",
            title: title,
            journal: PaperReferenceSummary.nonBlank(item["source"] as? String),
            year: year,
            authors: PaperReferenceSummary.nonBlank(authors),
            volume: PaperReferenceSummary.nonBlank(item["volume"] as? String),
            firstPage: PaperReferenceSummary.nonBlank(firstPage),
            pubMedID: pmid
        )
    }

    /// An OpenAlex work as a record a reference entry can name: one with a DOI as
    /// `SlideCitationService.parseOpenAlexWork` reads it, else one PubMed indexes (an article
    /// from before DOIs, "Fed Proc" 1970), with its PubMed id and no DOI. Its venue is left out
    /// when OpenAlex names PubMed itself, a repository, as where the work is.
    static func parseOpenAlexReferenceWork(_ work: [String: Any]) -> SlideCitationService.ResolvedPaper? {
        if let record = SlideCitationService.parseOpenAlexWork(work) { return record }
        guard let title = work["title"] as? String, !title.isEmpty,
              let pmidAddress = (work["ids"] as? [String: Any])?["pmid"] as? String,
              let pmid = pmidAddress.split(separator: "/").last.map(String.init),
              !pmid.isEmpty, pmid.allSatisfy(\.isNumber) else { return nil }
        let source = (work["primary_location"] as? [String: Any])?["source"] as? [String: Any]
        let journal = (source?["type"] as? String) == "repository" ? nil : source?["display_name"] as? String
        let authors = (work["authorships"] as? [[String: Any]])?
            .compactMap { ($0["author"] as? [String: Any])?["display_name"] as? String }
            .joined(separator: "; ")
        let biblio = work["biblio"] as? [String: Any]
        return SlideCitationService.ResolvedPaper(
            doi: "",
            title: title,
            journal: journal,
            year: (work["publication_year"] as? Int).map(String.init),
            authors: PaperReferenceSummary.nonBlank(authors),
            volume: PaperReferenceSummary.nonBlank(biblio?["volume"] as? String),
            firstPage: PaperReferenceSummary.nonBlank(biblio?["first_page"] as? String),
            pubMedID: pmid
        )
    }

    private enum Fetched {
        /// `reset`: the seconds until a catalog's daily allowance starts again, where it says so.
        case success(status: Int, data: Data, reset: String?)
        case failure(String)
    }

    private static func fetch(_ url: URL) async -> Fetched {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("ForeverLM (mailto:support@foreverlm.com)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await (CrossrefQueue.serves(url) ? CrossrefQueue.shared.data(for: request) : URLSession.shared.data(for: request))
            let http = response as? HTTPURLResponse
            return .success(
                status: http?.statusCode ?? 0, data: data, reset: http?.value(forHTTPHeaderField: "X-RateLimit-Reset")
            )
        } catch {
            return .failure(error.localizedDescription)
        }
    }
}

/// Reads a paper's reference list, finds the link of each entry, and keeps both.
///
/// Free and deterministic apart from the catalogs: the entries come from the PDF's own text
/// (`PaperReferenceParser`), an entry's printed DOI or address is its link, and one that prints
/// none is looked up in Crossref (the whole entry, then the printed title) and OpenAlex and
/// takes a record only when the entry prints it (`PaperReferenceCatalogMatch`). It never
/// decides what an entry is by guessing.
///
/// One model step follows a paper's first list (product owner, 2026-11-11, asked whether a
/// model should read what the free pass leaves unlinked: "Yes, add it"): the entries still
/// without a link are read once by the Paper Reference Extraction model, which only says what
/// each entry's title, authors and year are, through a line the PDF read with no spaces or
/// two entries run together. The catalogs are then searched by those words and a record is
/// taken by the same rule as before, against the entry as the paper prints it, so the model
/// finds a search and never a link. It is the learner's to turn off
/// (`PaperReferenceModelReading`), stops at the daily background limit, and is not run for
/// lists a new parser version reads again: that is a whole library at once.
///
/// A last step, on that same first list and the same switch, searches the web for an entry
/// the catalogs still left without a link (product owner, 2027-01-02: a paper a Google search
/// finds must get a link). The model returns only a DOI; Crossref confirms it, and the entry
/// must print the record, so the model never supplies a link. Each such entry stores that a
/// web search is owed, so a failed search is asked again and a library re-read never starts one.
///
/// Durable and resumable: the list is stored before any catalog is asked, each answer is stored
/// as it comes, and a catalog that does not answer leaves its entries to be asked again at the
/// next drain, up to `maximumPaperReferenceReadAttempts` (waiting for OpenAlex's next day
/// costs none). A failure never blocks reading the
/// paper: nothing here touches the source itself.
actor PaperReferenceLinkService {

    struct Outcome: Equatable, Sendable {
        /// Entries the stored list holds after the read.
        let entryCount: Int
        /// Entries that name a paper.
        let linkedCount: Int
        /// Entries a catalog did not answer for (offline, rate-limited); asked again next time.
        let unansweredCount: Int
        /// Entries read from the PDF this time, 0 when the stored list was kept as it was.
        let readCount: Int
        /// The paper has no PDF here to read.
        let hasNoFile: Bool

        var isComplete: Bool { unansweredCount == 0 }
    }

    struct DrainResult: Equatable, Sendable {
        let papersRead: Int
        let remaining: Int
    }

    typealias TextReader = @Sendable (StudioArticle) async -> String?
    /// The model's reading of entries left without a link, one entry a line: nil when the
    /// model may not be asked now (switched off, no model chosen, the daily limit reached).
    typealias EntryReader = @Sendable (StudioArticle, String) async throws -> [SlideCitationService.ExtractedCitation]?
    /// A web search for one unlinked entry: a DOI the model found, or nil when it found none
    /// or may not be asked. The DOI is confirmed against Crossref and the printed entry.
    typealias DOIFinder = @Sendable (StudioArticle, String) async throws -> String?

    /// Entries asked at once. The pacers hold the rate; this holds the load.
    static let concurrentLookups = 3

    private let storage: StorageService
    private let catalogs: PaperReferenceCatalogs
    private let readText: TextReader
    private let readEntries: EntryReader?
    private let findDOI: DOIFinder?
    private var isDraining = false
    /// Papers with entries left for a catalog whose searches for the day are used up: the queue
    /// passes over them until it takes searches again.
    private var waitingForSearches = Set<String>()
    private static let running = RunningSources()

    init(
        storage: StorageService,
        catalogs: PaperReferenceCatalogs = .live,
        readText: @escaping TextReader = PaperReferenceLinkService.pdfText,
        readEntries: EntryReader? = nil,
        findDOI: DOIFinder? = nil
    ) {
        self.storage = storage
        self.catalogs = catalogs
        self.readText = readText
        self.readEntries = readEntries
        self.findDOI = findDOI
    }

    /// One paper at a time anywhere in the process: the app's drain and an assistant's
    /// `resolve_paper_references` may name the same paper.
    private actor RunningSources {
        private var held = Set<String>()
        func begin(_ id: String) -> Bool { held.insert(id).inserted }
        func end(_ id: String) { held.remove(id) }
    }

    // MARK: One paper

    /// Reads the paper's reference list when it has none stored (or `force`), then asks the
    /// catalogs about every entry that has no answer yet. Idempotent: a paper already read and
    /// answered is returned as it stands.
    func resolve(sourceID: String, force: Bool = false) async throws -> Outcome {
        guard await Self.running.begin(sourceID) else {
            let stored = try await storage.loadPaperReferences(sourceID: sourceID)
            return Outcome(
                entryCount: stored.count, linkedCount: stored.filter(\.isLinked).count,
                unansweredCount: 0, readCount: 0, hasNoFile: false
            )
        }
        defer { Task { await Self.running.end(sourceID) } }

        guard let article = try await storage.loadSourceWithoutContent(sourceID), article.sourceType == .paper else {
            try await storage.dropPaperReferences(sourceID: sourceID)
            return Outcome(entryCount: 0, linkedCount: 0, unansweredCount: 0, readCount: 0, hasNoFile: false)
        }
        let state = try await storage.paperReferenceReadState(sourceID: sourceID)
        let pdfPath = article.localFilePath.map { StorageService.relativeSourcePath($0) }
        // A paper's first list: none was stored before this read. `entry_count` is not used:
        // a save that queues a re-read used to zero it and start the paid steps on the library.
        let hadNoList = try await storage.loadPaperReferences(sourceID: sourceID).isEmpty

        var readCount = 0
        // Crossref did not answer for the paper's list: asked again at the next drain.
        var listUnanswered = false
        let readByOlderParser = state.map {
            $0.parserVersion < PaperReferenceParser.rereadsListsBefore && ($0.authoredBy ?? "app") == "app"
        } ?? false
        if force || state == nil || state?.entryCount == 0 || readByOlderParser {
            guard let text = await readText(article) else {
                try await storage.finishPaperReferenceRead(
                    sourceID: sourceID, pdfPath: pdfPath, failure: nil, authoredBy: "app"
                )
                return Outcome(entryCount: 0, linkedCount: 0, unansweredCount: 0, readCount: 0, hasNoFile: true)
            }
            let entries = await Task.detached(priority: .utility) {
                PaperReferenceParser.entries(inPaperText: text)
            }.value
            let now = Date()
            var list = entries.map { Self.initialReference(for: $0, sourceID: sourceID, now: now) }
            // A list the PDF does not yield (no heading, numbers in a column of their own): the
            // one the publisher deposited, when it can be told what each citation calls an entry.
            if list.isEmpty, let doi = PaperReferenceIdentity.normalizedDOI(article.doi) {
                switch await catalogs.depositedReferences(doi) {
                case .unavailable:
                    listUnanswered = true
                case .answered(let deposited):
                    list = await Task.detached(priority: .utility) {
                        DepositedReferenceList.references(from: deposited, citedIn: text, sourceID: sourceID, now: now)
                    }.value
                }
            }
            readCount = list.count
            try await storage.replacePaperReferenceList(sourceID: sourceID, entries: list)
            // An open paper's citations work from here on; the catalogs take a minute or more.
            if !list.isEmpty {
                NotificationCenter.default.post(name: .paperReferencesDidChange, object: sourceID)
            }
        }

        let unanswered = try await askCatalogs(sourceID: sourceID) + (listUnanswered ? 1 : 0)
        let waitsForSearches = unanswered > 0 && catalogs.dailySearchesAreSpent()
        if waitsForSearches { waitingForSearches.insert(sourceID) }
        if hadNoList, readCount > 0 {
            await askModel(about: article)
            try await storage.markPaperReferenceWebSearchOwed(sourceID: sourceID)
        }
        await askWeb(about: article)
        let webOwed = try await storage.paperReferenceWebSearchOwedCount(sourceID: sourceID)
        try await storage.finishPaperReferenceRead(
            sourceID: sourceID,
            pdfPath: pdfPath,
            failure: unanswered == 0 ? nil : "\(unanswered) reference(s) were not answered by a catalog",
            authoredBy: "app",
            keepQueued: findDOI != nil && webOwed > 0,
            countsAttempt: !waitsForSearches
        )
        let stored = try await storage.loadPaperReferences(sourceID: sourceID)
        return Outcome(
            entryCount: stored.count,
            linkedCount: stored.filter(\.isLinked).count,
            unansweredCount: unanswered,
            readCount: readCount,
            hasNoFile: false
        )
    }

    /// Asks the catalogs about each entry still without an answer, a few at a time, storing
    /// each result as it arrives. Returns how many were not answered.
    private func askCatalogs(sourceID: String) async throws -> Int {
        let pending = try await storage.loadPaperReferences(sourceID: sourceID).filter(Self.needsCatalog)
        guard !pending.isEmpty else { return 0 }
        var unanswered = 0
        let catalogs = self.catalogs
        var index = 0
        while index < pending.count, !Task.isCancelled {
            let batch = Array(pending[index..<min(index + Self.concurrentLookups, pending.count)])
            index += batch.count
            let results = await withTaskGroup(of: (PaperReference, Bool).self) { group in
                for reference in batch {
                    group.addTask { await Self.resolved(reference, catalogs: catalogs) }
                }
                var gathered: [(PaperReference, Bool)] = []
                for await result in group { gathered.append(result) }
                return gathered
            }
            for (reference, answered) in results {
                if answered {
                    try await storage.savePaperReference(reference)
                } else {
                    unanswered += 1
                }
            }
        }
        return unanswered + max(0, pending.count - index)
    }

    // MARK: The model step

    /// The most text one request carries, and the most requests one paper gets: a list the
    /// catalogs were down for is hundreds of entries, and they are asked again for free.
    static let modelChunkCharacters = 12_000
    static let maximumModelChunks = 3

    /// Reads the entries still without a link with the model and links what the catalogs then
    /// vouch for. A failure costs only those links: it is logged and the paper's list stands.
    private func askModel(about article: StudioArticle) async {
        guard let readEntries else { return }
        do {
            var unlinked = try await storage.loadPaperReferences(sourceID: article.id).filter(Self.needsModel)
            guard !unlinked.isEmpty else { return }
            for chunk in Self.modelChunks(of: unlinked).prefix(Self.maximumModelChunks) {
                guard !Task.isCancelled, let citations = try await readEntries(article, chunk) else { return }
                let linked = await Self.linked(unlinked, readAs: citations, catalogs: catalogs)
                for reference in linked {
                    try await storage.savePaperReference(reference)
                }
                let done = Set(linked.map(\.ordinal))
                unlinked.removeAll { done.contains($0.ordinal) }
                referenceLinkLogger.info(
                    "The model read \(citations.count) entry(ies) of \(article.id, privacy: .public); \(linked.count) linked"
                )
            }
        } catch {
            referenceLinkLogger.error(
                "The model step for \(article.id, privacy: .public) failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    /// Whether the model is asked about the entry: it names no paper, and no assistant wrote it.
    static func needsModel(_ reference: PaperReference) -> Bool {
        !reference.isLinked && reference.origin != .agent
    }

    /// The entries' text, one a line, in requests of at most `modelChunkCharacters`.
    static func modelChunks(of references: [PaperReference]) -> [String] {
        var chunks: [String] = []
        var current = ""
        for reference in references {
            let line = reference.text.split(whereSeparator: \.isNewline).joined(separator: " ")
            if !current.isEmpty, current.count + line.count + 1 > modelChunkCharacters {
                chunks.append(current)
                current = ""
            }
            current += current.isEmpty ? line : "\n" + line
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    /// What the catalogs are searched for from the model's reading of an entry: its first
    /// authors, title, venue, volume, pages and year. Nil for a reading that names too little
    /// to search by: no title, and no author beside a venue or a year.
    static func catalogQuery(for citation: SlideCitationService.ExtractedCitation) -> String? {
        func clean(_ value: String?) -> String? { PaperReferenceSummary.nonBlank(value) }
        let title = clean(citation.title)
        let authors = clean(citation.authors).map { String($0.prefix(80)) }
        let journal = clean(citation.journal)
        let year = clean(citation.year)
        guard title != nil || (authors != nil && (journal != nil || year != nil)) else { return nil }
        let parts = [authors, title, journal, clean(citation.volume), clean(citation.pages), year].compactMap { $0 }
        return String(parts.joined(separator: " ").prefix(400))
    }

    /// Pure apart from the catalogs: the entries of `unlinked` that gain a link from the
    /// model's readings. Each reading is only a search. A record it finds is taken by an entry
    /// that prints it (`PaperReferenceCatalogMatch.accepted`, against the entry's own words)
    /// and opens with its first author, so of two papers a line ran together the entry keeps
    /// the one it is labelled by.
    static func linked(
        _ unlinked: [PaperReference],
        readAs citations: [SlideCitationService.ExtractedCitation],
        catalogs: PaperReferenceCatalogs
    ) async -> [PaperReference] {
        var open = unlinked
        var linked: [PaperReference] = []
        func take(_ pool: [SlideCitationService.ResolvedPaper]) -> Bool {
            var took = false
            for index in open.indices.reversed() {
                guard let record = PaperReferenceCatalogMatch.accepted(entry: open[index].text, among: pool),
                      opens(open[index].text, withFirstAuthorOf: record) else { continue }
                var reference = open.remove(at: index)
                let now = Date()
                apply(record, to: &reference)
                reference.catalogCheckedAt = now
                reference.updatedAt = now
                linked.append(reference)
                took = true
            }
            return took
        }
        for citation in citations {
            guard !open.isEmpty, !Task.isCancelled else { break }
            guard let query = catalogQuery(for: citation) else { continue }
            if case .answered(let pool) = await catalogs.crossrefCandidates(query), take(pool) { continue }
            if let title = PaperReferenceSummary.nonBlank(citation.title) {
                if case .answered(let byTitle) = await catalogs.crossrefTitleCandidates(title), take(byTitle) {
                    continue
                }
                if case .answered(let more) = await catalogs.openAlexCandidates(title) {
                    _ = take(more)
                }
            }
        }
        for index in open.indices.reversed() {
            guard !Task.isCancelled else { break }
            guard case .answered(let pool) = await catalogs.pubmedCitation(open[index].text),
                  let record = PaperReferenceCatalogMatch.accepted(entry: open[index].text, among: pool),
                  opens(open[index].text, withFirstAuthorOf: record) else { continue }
            var reference = open.remove(at: index)
            let now = Date()
            apply(record, to: &reference)
            reference.catalogCheckedAt = now
            reference.updatedAt = now
            linked.append(reference)
        }
        return linked.sorted { $0.ordinal < $1.ordinal }
    }

    /// The most web searches one paper's first list gets. Find Cited Papers uses the same cap.
    static let maximumWebLookups = 8

    /// Searches the web for entries that still owe a search, confirms each DOI against Crossref
    /// and the other records the catalogs hold for the entry, and keeps a link only when the
    /// entry prints the record. A failure leaves that entry owed, so the next drain asks again.
    /// At most `maximumWebLookups` searches a drain; the rest stay owed.
    private func askWeb(about article: StudioArticle) async {
        guard let findDOI else { return }
        do {
            let owed = try await storage.loadPaperReferences(sourceID: article.id)
                .filter { $0.webSearchOwed && Self.needsModel($0) }
            guard !owed.isEmpty else { return }
            var linked = 0
            for reference in owed.prefix(Self.maximumWebLookups) {
                guard !Task.isCancelled else { return }
                do {
                    guard let raw = try await findDOI(article, reference.text) else {
                        var settled = reference
                        settled.webSearchOwed = false
                        settled.updatedAt = Date()
                        try await storage.savePaperReference(settled)
                        continue
                    }
                    switch await Self.confirmedWebRecord(doi: raw, entry: reference.text, catalogs: catalogs) {
                    case .unavailable:
                        continue
                    case .answered(nil):
                        var settled = reference
                        settled.webSearchOwed = false
                        settled.updatedAt = Date()
                        try await storage.savePaperReference(settled)
                    case .answered(let record?):
                        var updated = reference
                        let now = Date()
                        Self.apply(record, to: &updated)
                        updated.catalogCheckedAt = now
                        updated.updatedAt = now
                        try await storage.savePaperReference(updated)
                        linked += 1
                    }
                } catch {
                    referenceLinkLogger.error(
                        "The web search for an entry of \(article.id, privacy: .public) failed: \(error.localizedDescription, privacy: .public)"
                    )
                }
            }
            if linked > 0 {
                referenceLinkLogger.info(
                    "The web search linked \(linked) entry(ies) of \(article.id, privacy: .public)"
                )
            }
        } catch {
            referenceLinkLogger.error(
                "The web search for \(article.id, privacy: .public) failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    /// The catalog record a web-search DOI names, when the entry prints it and no other
    /// accepted record names a different paper. A preprint DOI is refused when the published
    /// version also fits. Unavailable when Crossref could not be asked.
    static func confirmedWebRecord(
        doi raw: String,
        entry: String,
        catalogs: PaperReferenceCatalogs
    ) async -> ReferenceCatalogAnswer<SlideCitationService.ResolvedPaper?> {
        guard let doi = PaperReferenceIdentity.normalizedDOI(raw) else { return .answered(nil) }
        let record: SlideCitationService.ResolvedPaper
        switch await catalogs.recordForDOI(doi) {
        case .unavailable(let reason):
            return .unavailable(reason)
        case .answered(let found):
            guard let found else { return .answered(nil) }
            record = found
        }
        guard PaperReferenceCatalogMatch.accepts(record, entry: entry) else { return .answered(nil) }
        var pool = [record]
        switch await catalogs.crossrefCandidates(PaperReferenceIdentity.searchText(of: entry)) {
        case .unavailable(let reason):
            return .unavailable(reason)
        case .answered(let more):
            pool += more
        }
        if let title = PaperReferenceSummary.printedTitle(in: entry) {
            switch await catalogs.crossrefTitleCandidates(title) {
            case .unavailable(let reason):
                return .unavailable(reason)
            case .answered(let more):
                pool += more
            }
        }
        guard let accepted = PaperReferenceCatalogMatch.accepted(entry: entry, among: pool) else {
            return .answered(nil)
        }
        return .answered(accepted)
    }

    /// Whether the entry opens with the record's first author: the surname stands in its
    /// first words. A record that names no authors is not held to it.
    static func opens(_ entry: String, withFirstAuthorOf record: SlideCitationService.ResolvedPaper) -> Bool {
        guard let surname = SlideCitationService.firstAuthorSurname(record.authors) else { return true }
        func letters(_ value: some StringProtocol) -> String {
            String(value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter(\.isLetter))
        }
        let key = letters(surname)
        guard key.count >= 2 else { return false }
        return letters(entry.prefix(120)).contains(key)
    }

    // MARK: Pure steps

    /// An entry as the PDF prints it, with the identity it prints itself: no catalog asked.
    static func initialReference(for entry: PaperReferenceParser.Entry, sourceID: String, now: Date) -> PaperReference {
        var reference = PaperReference(sourceID: sourceID, ordinal: entry.ordinal, label: entry.label, text: entry.text, updatedAt: now)
        if let printed = PaperReferenceIdentity.printedLink(in: entry.text) {
            reference.url = printed.url
            reference.doi = printed.doi
            reference.origin = printed.origin
        }
        return reference
    }

    /// Whether a catalog is still owed an answer about the entry: it has none, or it has a DOI
    /// and no record of what the DOI names.
    static func needsCatalog(_ reference: PaperReference) -> Bool {
        reference.catalogCheckedAt == nil && reference.origin != .agent
    }

    /// The entry after the catalogs were asked, and whether they answered. An entry that prints a
    /// DOI keeps it and takes the record's title, authors, venue and year; one that prints
    /// nothing is matched against Crossref's whole-entry search, then Crossref by the printed
    /// title, then PubMed, then OpenAlex; one that prints another address (an arXiv id, a web page) has
    /// nothing to look up.
    static func resolved(
        _ reference: PaperReference,
        catalogs: PaperReferenceCatalogs
    ) async -> (PaperReference, Bool) {
        var reference = reference
        let now = Date()
        if let doi = reference.doi {
            switch await catalogs.recordForDOI(doi) {
            case .unavailable(let reason):
                noteUnanswered(reason)
                return (reference, false)
            case .answered(let record):
                if let record { fillMetadata(of: &reference, from: record) }
                reference.catalogCheckedAt = now
                reference.updatedAt = now
                return (reference, true)
            }
        }
        if reference.url != nil {
            reference.catalogCheckedAt = now
            reference.updatedAt = now
            return (reference, true)
        }
        let search = PaperReferenceIdentity.searchText(of: reference.text)
        switch await catalogs.crossrefCandidates(search) {
        case .unavailable(let reason):
            noteUnanswered(reason)
            return (reference, false)
        case .answered(let pool):
            var match = PaperReferenceCatalogMatch.accepted(entry: reference.text, among: pool)
            if match == nil, let title = PaperReferenceSummary.printedTitle(in: reference.text) {
                switch await catalogs.crossrefTitleCandidates(title) {
                case .unavailable(let reason):
                    noteUnanswered(reason)
                    return (reference, false)
                case .answered(let more):
                    match = PaperReferenceCatalogMatch.accepted(entry: reference.text, among: more)
                }
            }
            if match == nil {
                switch await catalogs.pubmedCitation(reference.text) {
                case .unavailable(let reason):
                    // Never waited for: OpenAlex is asked next and settles the entry. Its matcher
                    // sent every request to a web page on 2027-01-02, and waiting for it left
                    // every unmatched entry unanswered.
                    noteUnanswered(reason)
                case .answered(let more):
                    match = PaperReferenceCatalogMatch.accepted(entry: reference.text, among: more)
                }
            }
            // Last, as its free searches are few a day (`OpenAlexAllowance`).
            if match == nil {
                switch await catalogs.openAlexCandidates(Self.openAlexSearchText(of: reference.text)) {
                case .unavailable(let reason):
                    noteUnanswered(reason)
                    return (reference, false)
                case .answered(let more):
                    match = PaperReferenceCatalogMatch.accepted(entry: reference.text, among: more)
                }
            }
            if let match { apply(match, to: &reference) }
            reference.catalogCheckedAt = now
            reference.updatedAt = now
            return (reference, true)
        }
    }

    /// The stored failure only counts the entries; this says which catalog and why.
    private static func noteUnanswered(_ reason: String) {
        referenceLinkLogger.notice("A reference was not answered: \(reason, privacy: .public)")
    }

    /// What OpenAlex is searched for: the title the entry prints, else the entry.
    static func openAlexSearchText(of entry: String) -> String {
        PaperReferenceSummary.printedTitle(in: entry) ?? PaperReferenceIdentity.searchText(of: entry)
    }

    /// A catalog record as the entry's link and description: its DOI, else its PubMed page.
    static func apply(_ record: SlideCitationService.ResolvedPaper, to reference: inout PaperReference) {
        if record.doi.isEmpty, let pmid = record.pubMedID {
            reference.doi = nil
            reference.url = PaperReferenceIdentity.url(forPubMedID: pmid)
        } else {
            let doi = record.doi.lowercased()
            reference.doi = doi
            reference.url = PaperReferenceIdentity.url(forDOI: doi)
        }
        reference.origin = .catalog
        reference.webSearchOwed = false
        fillMetadata(of: &reference, from: record)
    }

    static func fillMetadata(of reference: inout PaperReference, from record: SlideCitationService.ResolvedPaper) {
        reference.title = reference.title ?? record.title
        reference.authors = reference.authors ?? record.authors
        reference.journal = reference.journal ?? record.journal
        reference.year = reference.year ?? record.year
    }

    // MARK: Reading the file

    /// The paper's PDF text, every page (the list is at the end, which a page cap drops), off
    /// the main actor. Nil when the paper has no PDF on this Mac.
    static let pdfText: TextReader = { article in
        #if canImport(PDFKit)
        return await Task.detached(priority: .utility) { () -> String? in
            guard let document = article.pdfPages?.document() else { return nil }
            let text = PDFTextExtractor.embeddedText(from: document, pages: 0..<document.pageCount)
            return text.isEmpty ? nil : text
        }.value
        #else
        return nil
        #endif
    }

    // MARK: Queue

    /// Reads and links the papers owed it, newest first, until none is left, a catalog stops
    /// answering, the Mac is in Low Power Mode, or the task is cancelled. Bounded per paper and
    /// resumable: a quit loses at most the paper in hand.
    func drain() async -> DrainResult {
        guard !isDraining else { return DrainResult(papersRead: 0, remaining: await remaining()) }
        isDraining = true
        defer { isDraining = false }

        // A paper read by an older parser version is read again by this one.
        do {
            try await storage.requeueOlderPaperReferenceReads()
            if findDOI != nil {
                try await storage.requeuePaperReferenceWebSearches()
            }
        } catch {
            referenceLinkLogger.error("Could not queue empty reference reads again: \(error.localizedDescription, privacy: .public)")
        }
        if !catalogs.dailySearchesAreSpent() { waitingForSearches = [] }
        var papersRead = 0
        while !Task.isCancelled {
            if ProcessInfo.processInfo.isLowPowerModeEnabled { break }
            let next: [PaperReferenceReadCandidate]
            do {
                next = try await storage.paperReferenceReadCandidates(limit: waitingForSearches.count + 1)
            } catch {
                referenceLinkLogger.error("Could not read the reference queue: \(error.localizedDescription, privacy: .public)")
                break
            }
            guard let candidate = next.first(where: { !waitingForSearches.contains($0.sourceID) }) else { break }
            do {
                let outcome = try await resolve(sourceID: candidate.sourceID)
                papersRead += 1
                // Every question went unanswered: offline or rate-limited. Stop until the next
                // trigger rather than spend every paper's attempts at network speed.
                if outcome.unansweredCount > 0, outcome.unansweredCount >= outcome.entryCount { break }
            } catch {
                referenceLinkLogger.error(
                    "Reading the references of \(candidate.sourceID, privacy: .public) failed: \(error.localizedDescription, privacy: .public)"
                )
                do {
                    try await storage.finishPaperReferenceRead(
                        sourceID: candidate.sourceID, pdfPath: nil, failure: error.localizedDescription, authoredBy: "app"
                    )
                } catch {
                    referenceLinkLogger.error("Could not record the failed reference read: \(error.localizedDescription, privacy: .public)")
                }
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        let left = await remaining()
        if papersRead > 0 {
            referenceLinkLogger.info("Read the references of \(papersRead) paper(s); \(left) remaining")
        }
        return DrainResult(papersRead: papersRead, remaining: left)
    }

    private func remaining() async -> Int {
        do {
            return try await storage.paperReferenceReadQueueCount()
        } catch {
            referenceLinkLogger.error("Could not count the paper reference queue: \(error.localizedDescription, privacy: .public)")
            return 0
        }
    }
}


// MARK: - The model step's switch and its live reader

/// Whether a model reads the references the free pass leaves without a link, when a paper is
/// added, and the call that does it.
enum PaperReferenceModelReading {
    static var isEnabled: Bool {
        #if os(macOS)
        Preferences.value(Prefs.Discovery.paperReferenceModelReading)
        #else
        false
        #endif
    }

    #if os(macOS)
    static func setEnabled(_ enabled: Bool) {
        Preferences.set(enabled, for: Prefs.Discovery.paperReferenceModelReading)
    }
    #endif

    /// The reader the app's link service runs: on the Paper Reference Extraction task's own
    /// model and its backups, charged to the paper, and nil (nothing asked) while the switch is
    /// off, no model is chosen, or the daily background limit is reached.
    static func reader(aiService: AIService, budget: BackgroundAIBudget) -> PaperReferenceLinkService.EntryReader {
        { article, entries in
            guard isEnabled,
                  let config = KeychainService.resolveConfig(for: .paperReferenceExtraction),
                  await budget.check().allowsBackgroundSpend else { return nil }
            return try await AIUsageAttribution.withSource(AIUsageSource(source: article)) {
                try await AIBackgroundRetry.run(config: config) { candidate in
                    try await aiService.extractPaperReferences(
                        paperTitle: article.title,
                        content: entries,
                        config: candidate
                    )
                }
            }
        }
    }

    /// The web search the app runs for an entry the catalogs left without a link: on the
    /// Citation Resolution task, with web search, charged to the paper, and nil while the
    /// unlinked-reference switch is off, no model is chosen, or the daily background limit is
    /// reached. The reply is a DOI; `confirmedWebRecord` decides whether the entry takes it.
    static func doiFinder(aiService: AIService, budget: BackgroundAIBudget) -> PaperReferenceLinkService.DOIFinder {
        { article, entry in
            guard isEnabled,
                  let config = KeychainService.resolveConfig(for: .citationResolution),
                  await budget.check().allowsBackgroundSpend else { return nil }
            return try await AIUsageAttribution.withSource(AIUsageSource(source: article)) {
                try await AIBackgroundRetry.run(config: config) { candidate in
                    var accumulated = ""
                    let stream = await aiService.streamChat(
                        system: Prompts.paperReferenceWebLookup,
                        messages: [(role: "user", content: "Find this paper and return its DOI.\n\n\(entry)")],
                        config: candidate,
                        maxTokens: 2_000,
                        webSearch: true
                    )
                    for try await chunk in stream { accumulated += chunk }
                    return SlideCitationService.decodeWebLookup(accumulated)
                }
            }
        }
    }
}
