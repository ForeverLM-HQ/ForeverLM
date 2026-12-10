import Foundation
import Observation
import Testing
import XCTest
@testable import ForeverLM

@MainActor
struct SyncedStorageObserverTests {
    @Test("a notebook preference stays shared while visible and releases after its last reader")
    func notebookObserverLifetime() {
        let key = Prefs.Families.notebookThinkFirst.key(UUID().uuidString).name
        let nextKey = Prefs.Families.notebookThinkFirst.key(UUID().uuidString).name
        let first = SyncedStorageObserver.Subscription()
        var second: SyncedStorageObserver.Subscription? = SyncedStorageObserver.Subscription()
        weak var original: SyncedStorageObserver?
        autoreleasepool {
            original = first.observer(for: key)
            #expect(original != nil)
            #expect(second?.observer(for: key) === original)
            let next = first.observer(for: nextKey)
            #expect(next !== original)
            #expect(original != nil)
            second = nil
        }
        #expect(original == nil)
        #expect(SyncedStorageObserver.shared(for: nextKey) === first.observer(for: nextKey))
    }

    @Test("all views of one key share each in-memory revision")
    func keyedChanges() {
        let key = "test.preference.\(UUID().uuidString)"
        let other = "test.preference.\(UUID().uuidString)"
        defer {
            PreferenceStore.remove(forKey: key)
            PreferenceStore.remove(forKey: other)
        }
        let observer = SyncedStorageObserver.shared(for: key)
        #expect(observer === SyncedStorageObserver.shared(for: key))
        #expect(observer.storedObject == nil)
        PreferenceStore.set(true, forKey: key)
        #expect(observer.storedObject as? Bool == true)
        #expect(observer.revision == 1)
        PreferenceStore.set(1, forKey: key)
        PreferenceStore.set("unrelated", forKey: other)
        #expect(observer.revision == 1)
        PreferenceStore.remove(forKey: key)
        #expect(observer.revision == 2)
        #expect(observer.storedObject == nil)
        PreferenceStore.remove(forKey: key)
        #expect(observer.revision == 2)
    }

    @Test("legacy defaults writes and removals reach the shared snapshot")
    func rawChanges() async {
        let key = "test.preference.\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let observer = SyncedStorageObserver.shared(for: key)
        for expected: String? in ["compact", "roomy", nil] {
            let changed = XCTestExpectation(description: "raw preference was observed")
            withObservationTracking {
                _ = observer.storedObject
            } onChange: { changed.fulfill() }
            if let expected {
                UserDefaults.standard.set(expected, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
            let result = await XCTWaiter.fulfillment(of: [changed], timeout: 3)
            #expect(result == .completed)
            #expect(observer.storedObject as? String == expected)
        }
        #expect(observer.revision == 3)
    }
}
