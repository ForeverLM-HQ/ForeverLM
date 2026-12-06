import Foundation
import Testing
@testable import ForeverLM

struct WatchPlanTests {
    @Test("A day from an older phone still decodes without a plan")
    func olderPhone() throws {
        let data = try PropertyListEncoder().encode(WatchDay.empty)
        var plist = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        plist.removeValue(forKey: "plan")
        plist.removeValue(forKey: "planError")
        let oldData = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        let decoded = try PropertyListDecoder().decode(WatchDay.self, from: oldData)
        #expect(decoded.plan == nil)
        #expect(decoded.planError == nil)
    }

    @Test("A plan checkmark preserves the quarter, week and exact source line across the bridge")
    func checkmarkIdentity() throws {
        let command = WatchCommand.setDeliverable(quarterID: "plan-2027-q1", monday: Date(timeIntervalSince1970: 1_798_416_000),
            source: "Read [the chapter](foreverlm://source/example) · Thu", done: true)
        let data = try #require(WatchBridge.encode(command))
        #expect(WatchBridge.decode(WatchCommand.self, from: data) == command)
    }

    @Test("Plan read errors survive transport so the watch can show them")
    func readError() throws {
        var day = WatchDay.empty
        day.planError = "The Page has not reached this iPhone yet."
        let data = try #require(WatchBridge.encode(day))
        #expect(WatchBridge.decode(WatchDay.self, from: data)?.planError == day.planError)
    }
    @Test("Plan text draws Markdown labels and resolves bare app addresses")
    func readableLinks() throws {
        let renderer = try WatchPlanText(titles: ["source/example": "Cell signals", "doc/notes": "Lab notes"])
        #expect(renderer.plain("Explain [the figure](foreverlm://source/example)") == "Explain the figure")
        #expect(renderer.plain("Read foreverlm://source/example then foreverlm://doc/notes") == "Read Cell signals then Lab notes")
        #expect(renderer.plain("Read foreverlm://source/missing") == "Read Source unavailable")
        #expect(renderer.plain("Read https://example.org") == "Read https://example.org")
    }

}
