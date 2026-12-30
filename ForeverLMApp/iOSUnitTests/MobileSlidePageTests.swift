import CoreGraphics
import Testing
@testable import ForeverLM

@MainActor
@Suite("A slide's page on the phone")
struct MobileSlidePageTests {
    @Test("A slide a few points taller than 16:9 loses the strip along its foot; any other shape is kept")
    func trims() {
        let strip = MobileSlidePage.trimmed(CGRect(x: 24, y: 112, width: 1_072, height: 607.5))
        #expect(strip == CGRect(x: 24, y: 112, width: 1_072, height: 603))
        let exact = CGRect(x: 0, y: 0, width: 1_120, height: 630)
        #expect(MobileSlidePage.trimmed(exact) == exact)
        let square = CGRect(x: 0, y: 0, width: 800, height: 800)
        #expect(MobileSlidePage.trimmed(square) == square)
    }

    @Test("The page is laid out tall enough for a slide low on it, and never without end")
    func height() {
        #expect(MobileSlidePage.pageHeight(for: CGRect(x: 0, y: 0, width: 1_120, height: 630)) == 630)
        #expect(MobileSlidePage.pageHeight(for: CGRect(x: 24, y: 112, width: 1_072, height: 603)) == 715)
        #expect(MobileSlidePage.pageHeight(for: CGRect(x: 0, y: 90_000, width: 1_120, height: 630)) == MobileSlidePage.tallest)
    }
}
