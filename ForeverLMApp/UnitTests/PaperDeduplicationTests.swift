import Testing
@testable import ForeverLM

@Suite("normalizedPaperTitle")
@MainActor
struct NormalizedPaperTitleTests {
    @Test("Lowercases title")
    func lowercases() {
        let result = StudioViewModel.normalizedPaperTitle("Attention Is All You Need")
        #expect(result == "attention is all you need")
    }

    @Test("Preserves publisher suffix after pipe")
    func preservesPipeSuffix() {
        let result = StudioViewModel.normalizedPaperTitle("Mitochondria as signaling organelles | BMC Biology | Springer Nature Link")
        #expect(result == "mitochondria as signaling organelles | bmc biology | springer nature link")
    }

    @Test("Preserves publisher suffix after dash")
    func preservesDashSuffix() {
        let result = StudioViewModel.normalizedPaperTitle("Some Paper Title - ScienceDirect")
        #expect(result == "some paper title - sciencedirect")
    }

    @Test("Does not collapse whitespace around colons")
    func preservesColonSpacing() {
        let a = StudioViewModel.normalizedPaperTitle("SCALE:Scalable Conditional Atlas-Level Endpoint transport")
        let b = StudioViewModel.normalizedPaperTitle("SCALE: Scalable Conditional Atlas-Level Endpoint transport")
        #expect(a != b)
    }

    @Test("Preserves multiple spaces")
    func preservesMultipleSpaces() {
        let result = StudioViewModel.normalizedPaperTitle("Title  with   extra    spaces")
        #expect(result == "title  with   extra    spaces")
    }

}

/// The comparison a URL import makes when no DOI resolved, so the title is all it has.
/// `normalizedPaperTitle` deliberately keeps a publisher suffix (it is an exact key), so
/// the version comparison is what has to see past one.
@Suite("Page-title duplicates at import")
@MainActor
struct PageTitleDuplicateTests {
    /// The live case: a Metabolism review imported twice, once with the publisher's page
    /// title. Exact normalization keeps the suffix and misses it; the version comparison
    /// folds it to one extra word and stays inside the overlap threshold.
    @Test("A publisher suffix does not hide a duplicate")
    func publisherSuffixStillMatches() {
        let held = "Overview of methods that determine mitochondrial function in human disease"
        let scraped = "Overview of methods that determine mitochondrial function in human disease - Metabolism"
        #expect(StudioViewModel.normalizedPaperTitle(held) != StudioViewModel.normalizedPaperTitle(scraped))
        #expect(StudioViewModel.paperTitlesNearlyMatch(
            Set(StudioViewModel.paperVersionTitleWords(held)),
            Set(StudioViewModel.paperVersionTitleWords(scraped))
        ))
    }

    @Test("A ScienceDirect suffix does not hide a duplicate")
    func scienceDirectSuffixStillMatches() {
        let held = "Mild mitochondrial uncoupling impacts cellular aging in human muscles in vivo"
        let scraped = held + " - ScienceDirect"
        #expect(StudioViewModel.paperTitlesNearlyMatch(
            Set(StudioViewModel.paperVersionTitleWords(held)),
            Set(StudioViewModel.paperVersionTitleWords(scraped))
        ))
    }

    /// The matching must stay narrow enough to keep two real papers apart. These share a
    /// subject and several words, and are different work.
    @Test("Two different papers on one subject do not match")
    func differentPapersDoNotMatch() {
        let a = "Mitochondrial membrane potential declines with age in human fibroblasts"
        let b = "Mitochondrial calcium uptake declines with age in human cardiomyocytes"
        #expect(!StudioViewModel.paperTitlesNearlyMatch(
            Set(StudioViewModel.paperVersionTitleWords(a)),
            Set(StudioViewModel.paperVersionTitleWords(b))
        ))
    }

    /// A long publisher tail puts the word overlap out of reach (0.44 here), so the import
    /// check also compares the part before the first separator. Four words is the floor, so
    /// a stem too short to identify a paper is never searched for.
    @Test("A long pipe suffix needs the stem, not the overlap")
    func longPipeSuffixNeedsStem() {
        let held = "Mitochondria as signaling organelles"
        let scraped = "Mitochondria as signaling organelles | BMC Biology | Springer Nature Link"
        #expect(!StudioViewModel.paperTitlesNearlyMatch(
            Set(StudioViewModel.paperVersionTitleWords(held)),
            Set(StudioViewModel.paperVersionTitleWords(scraped))
        ))
        let stem = String(scraped[scraped.startIndex..<scraped.range(of: " | ")!.lowerBound])
        #expect(StudioViewModel.paperVersionTitleWords(stem).count >= 4)
        #expect(StudioViewModel.paperVersionTitleKey(stem) == StudioViewModel.paperVersionTitleKey(held))
    }

    /// A DOI on each side that disagrees ends the comparison before any title is read.
    @Test("Contradicting DOIs outrank a matching title")
    func contradictingDOIsWin() {
        #expect(StudioViewModel.paperDOIsContradict("10.1016/j.metabol.2025.156300", "10.3390/ijms241512295"))
        #expect(!StudioViewModel.paperDOIsContradict(nil, "10.3390/ijms241512295"))
        #expect(!StudioViewModel.paperDOIsContradict("10.3390/IJMS241512295", "10.3390/ijms241512295"))
    }
}
