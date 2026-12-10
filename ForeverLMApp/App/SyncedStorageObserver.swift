import Foundation
import Observation

/// SwiftUI reads an in-memory snapshot shared by every view using the same key.
/// PreferenceStore names the keys it changes. Legacy writers and system defaults
/// send only a domain-wide notification, so read those snapshots off the UI thread.
@MainActor
@Observable
final class SyncedStorageObserver {
    @ObservationIgnored private let key: NSString
    private(set) var revision = 0
    @ObservationIgnored private var value: Any?

    var storedObject: Any? {
        _ = revision
        return value
    }

    static func shared(for key: String) -> SyncedStorageObserver {
        Registry.shared.observer(for: key)
    }

    private init(key: NSString) {
        self.key = key
        self.value = Self.read(key as String)
    }

    nonisolated private static func read(_ key: String) -> Any? {
        UserDefaults.standard.object(forKey: key)
    }

    /// SwiftUI keeps one subscription per mounted property. A reused view may switch notebooks.
    @MainActor
    final class Subscription {
        private var current: SyncedStorageObserver?

        nonisolated init() {}

        func observer(for key: String) -> SyncedStorageObserver {
            if let current, current.key as String == key { return current }
            let next = SyncedStorageObserver.shared(for: key)
            current = next
            return next
        }
    }

    private func publish(_ newValue: Any?) {
        if value == nil && newValue == nil { return }
        if let previous = value as? NSObject, previous.isEqual(newValue) { return }
        value = newValue
        revision &+= 1
    }

    @MainActor
    private final class Registry {
        static let shared = Registry()
        // A notebook has its own preference key. Its live observer owns the NSString key,
        // so closing its last view releases both sides of this entry.
        private let entries = NSMapTable<NSString, SyncedStorageObserver>.weakToWeakObjects()
        private var generation = 0
        private var sweepPending = false

        private init() {
            let center = NotificationCenter.default
            for name in [PreferenceStore.didChangeLocally, PreferenceStore.didChangeRemotely] {
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        guard let keys = note.userInfo?[PreferenceStore.changedKeysKey] as? Set<String>,
                              !keys.isEmpty else {
                            self.scheduleSweep()
                            return
                        }
                        self.generation &+= 1
                        for key in keys {
                            self.entries.object(forKey: key as NSString)?.publish(SyncedStorageObserver.read(key))
                        }
                    }
                }
            }
            center.addObserver(forName: UserDefaults.didChangeNotification, object: UserDefaults.standard,
                               queue: nil) { [weak self] _ in
                Task { @MainActor in self?.scheduleSweep() }
            }
        }

        func observer(for key: String) -> SyncedStorageObserver {
            let name = key as NSString
            if let existing = entries.object(forKey: name) { return existing }
            let entry = SyncedStorageObserver(key: name)
            entries.setObject(entry, forKey: name)
            return entry
        }

        private func scheduleSweep() {
            generation &+= 1
            guard !sweepPending else { return }
            sweepPending = true
            Task { @MainActor in
                // Take the keys after this turn's writes have coalesced. Do not
                // let an older background read undo a more recent keyed publish.
                let observers = Array(entries.dictionaryRepresentation().values)
                let keys = observers.map { $0.key as String }
                let requested = generation
                let snapshot = await Task.detached(priority: .utility) {
                    keys.map(SyncedStorageObserver.read)
                }.value
                sweepPending = false
                guard requested == generation else {
                    scheduleSweep()
                    return
                }
                for (observer, value) in zip(observers, snapshot) { observer.publish(value) }
            }
        }
    }
}
