import Foundation

/// One reference as a publisher deposits it with Crossref.
struct DepositedReference: Equatable, Sendable {
    /// The publisher's own name for the entry: "9514_CR12", "ref12", "10.1016/j.x.2020.01.001_bib12".
    let key: String
    var doi: String?
    /// The first author only, as Crossref keeps it.
    var author: String?
    var year: String?
    var title: String?
    var journal: String?
    var volume: String?
    var firstPage: String?
    /// The whole entry in one line, when the publisher sent it so.
    var unstructured: String?
}

/// A paper's reference list from what its publisher deposited with Crossref, for a PDF whose own
/// list can't be read.
///
/// The deposit says which papers are cited, not always what the text calls them, and a number
/// put on the wrong entry is a wrong link that reads as a fact. So a list is taken only when
/// that is settled: the paper cites by name and year and names these entries, or the publisher's
/// keys number them 1, 2, 3 with none left out.
enum DepositedReferenceList {

    /// The references of a Crossref work record.
    static func parse(_ message: [String: Any]) -> [DepositedReference] {
        (message["reference"] as? [[String: Any]] ?? []).map { item in
            func text(_ name: String) -> String? { PaperReferenceSummary.nonBlank((item[name] as? String).map(plain)) }
            return DepositedReference(
                key: item["key"] as? String ?? "",
                doi: PaperReferenceIdentity.normalizedDOI(item["DOI"] as? String),
                author: text("author"),
                year: text("year"),
                title: text("article-title") ?? text("volume-title"),
                journal: text("journal-title") ?? text("series-title"),
                volume: text("volume"),
                firstPage: text("first-page"),
                unstructured: text("unstructured")
            )
        }
    }

    /// The list as it is stored, or nothing when what a citation calls each entry isn't settled.
    static func references(
        from deposited: [DepositedReference], citedIn text: String, sourceID: String, now: Date
    ) -> [PaperReference] {
        guard deposited.count >= PaperReferenceParser.minimumEntries else { return [] }
        let named = deposited.enumerated().compactMap { index, item -> PaperReference? in
            let entry = entryText(item)
            guard let label = authorYearLabel(item, entry: entry), !entry.isEmpty else { return nil }
            return reference(item, ordinal: index + 1, label: label, text: entry, sourceID: sourceID, now: now)
        }
        let cited = Set(PrintedCitationReader.ReferenceList(named).marks(in: text)
            .filter { $0.style == .authorYear }.flatMap(\.ordinals))
        if cited.count >= 3, cited.count * 10 >= deposited.count * 3 { return named }

        guard let numbers = numbers(of: deposited.map(\.key)) else { return [] }
        return zip(numbers, deposited).compactMap { number, item in
            let entry = entryText(item)
            guard !entry.isEmpty else { return nil }
            return reference(item, ordinal: number, label: String(number), text: entry, sourceID: sourceID, now: now)
        }.sorted { $0.ordinal < $1.ordinal }
    }

    /// The number each key carries: the last run of digits, or one of the two before it
    /// ("e_1_3_3_12_2"), that over the whole list is 1 to its length, each once.
    static func numbers(of keys: [String]) -> [Int]? {
        guard !keys.isEmpty else { return nil }
        let runs = keys.map { key in key.split(whereSeparator: { !("0"..."9").contains($0) }).map(String.init) }
        for place in 0..<3 {
            let numbers = runs.compactMap { run -> Int? in
                guard run.count > place else { return nil }
                return Int(run[run.count - 1 - place])
            }
            if numbers.count == keys.count, Set(numbers) == Set(1...keys.count) { return numbers }
        }
        return nil
    }

    private static func reference(
        _ item: DepositedReference, ordinal: Int, label: String, text: String, sourceID: String, now: Date
    ) -> PaperReference {
        var reference = PaperReferenceLinkService.initialReference(
            for: PaperReferenceParser.Entry(ordinal: ordinal, label: label, text: text), sourceID: sourceID, now: now
        )
        if reference.doi == nil, let doi = item.doi {
            reference.doi = doi
            reference.url = PaperReferenceIdentity.url(forDOI: doi)
            reference.origin = .catalog
        }
        return reference
    }

    private static func authorYearLabel(_ item: DepositedReference, entry: String) -> String? {
        if let author = item.author, let year = item.year,
           year.range(of: #"^(?:1[89]|20)\d{2}[a-z]?$"#, options: .regularExpression) != nil,
           let surname = SlideCitationService.surname(inAuthorEntry: author) {
            return "\(surname) \(year)"
        }
        return PaperReferenceParser.authorYearLabel(of: entry)
    }

    /// The entry in one line: the publisher's own, less its number, or put together from its parts.
    static func entryText(_ item: DepositedReference) -> String {
        if let whole = item.unstructured {
            return whole.replacingOccurrences(
                of: #"^\s*(?:\[\d{1,3}\]|\(\d{1,3}\)|\d{1,3}\.)\s*"#, with: "", options: .regularExpression
            )
        }
        let place = [item.volume, item.firstPage].compactMap { $0 }.joined(separator: ":")
        let opening = [item.author, item.year.map { "(\($0))" }].compactMap { $0 }.joined(separator: " ")
        let venue = [item.journal, place.isEmpty ? nil : place].compactMap { $0 }.joined(separator: " ")
        let parts = [opening, item.title ?? "", venue].filter { !$0.isEmpty }
        return parts.isEmpty ? (item.doi.map { "doi:\($0)" } ?? "") : parts.joined(separator: ". ")
    }

    /// Crossref keeps a publisher's markup ("<i>Example</i>", "&amp;").
    private static func plain(_ value: String) -> String {
        value.replacingOccurrences(of: #"</?[A-Za-z][^<>]*>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
