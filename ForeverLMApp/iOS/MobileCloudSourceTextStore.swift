// The actor that stores the text of synced sources on the phone.

import Foundation
import OSLog

/// A source's text on the phone: the canonical `text` satellite (§3.5.30), fetched by name, with the
/// saved-offline copy and the disk cache in front of it.
actor MobileCloudSourceTextStore {
    static let shared = MobileCloudSourceTextStore()

    private static let logger = Logger(subsystem: "com.foreverlm.mobile", category: "CloudSourceTextStore")

    private let currentIndex: @Sendable () async -> MobileTextIndexer?
    private let files: MobileSourceFileStore
    private let offline: MobileOfflineSourceStore
    private let isPinned: @Sendable (String) -> Bool
    private var cachedText: [String: (hash: String, text: String)] = [:]

    init(currentIndex: @escaping @Sendable () async -> MobileTextIndexer? = {
        #if DEBUG
        if let preview = MobileAppHarness.backend { return MobileTextIndexer(satellites: preview.satellites) }
        #endif
        return await MobileSyncSession.startIfEnabled()?.textIndexer
    }, files: MobileSourceFileStore = .shared, offline: MobileOfflineSourceStore = .shared,
         isPinned: @escaping @Sendable (String) -> Bool = { MobileOfflinePins.contains($0) }) {
        self.currentIndex = currentIndex
        self.files = files
        self.offline = offline
        self.isPinned = isPinned
    }

    /// Text this phone just wrote and indexed in the replica, available before its upload returns.
    func storeSourceText(_ text: String, sourceID: String) async {
        cachedText[sourceID] = (text.sha256Hex, text)
        await files.storeText(text, sourceID: sourceID)
    }

    func loadSourceText(sourceID: String) async throws -> String {
        guard let index = await currentIndex() else {
            if isPinned(sourceID), let saved = await offline.savedText(sourceID: sourceID) { return saved }
            throw MobileCloudSourceTextError.missingRecord
        }
        let satellites = index.satellites
        guard let hash = try await satellites.projection.replica.read({ state in
            try MobileTextIndex.currentHash(sourceID: sourceID, in: state.connection)
        }) else { throw MobileCloudSourceTextError.missingSourceText }

        if let cached = cachedText[sourceID], cached.hash == hash { return cached.text }
        if let saved = await offline.savedText(sourceID: sourceID), saved.sha256Hex == hash {
            cachedText[sourceID] = (hash, saved)
            return saved
        }
        if let disk = await files.cachedText(sourceID: sourceID), disk.sha256Hex == hash {
            cachedText[sourceID] = (hash, disk)
            try await refreshPin(disk, sourceID: sourceID)
            return disk
        }

        guard let satellite = try await satellites.locate(.source, id: sourceID, pick: { envelope in
            guard let file = envelope.fields["files"]?["text"].flatMap(FileRef.init(json:)),
                  file.hash == hash else { return nil }
            return file
        }) else {
            throw MobileCloudSourceTextError.missingSourceText
        }
        let bytes = try await satellites.data(satellite)
        guard let text = String(data: bytes, encoding: .utf8), !text.isEmpty else {
            throw MobileCloudSourceTextError.missingSourceText
        }
        // The replica can receive another version while a fetch is suspended. Never publish the
        // older bytes over a newer pin or pass them to a chat whose sources have already changed.
        let latest = try await satellites.projection.replica.read { state in
            try MobileTextIndex.currentHash(sourceID: sourceID, in: state.connection)
        }
        guard latest == satellite.file.hash else {
            try Task.checkCancellation()
            return try await loadSourceText(sourceID: sourceID)
        }
        try await refreshPin(text, sourceID: sourceID)
        cachedText[sourceID] = (satellite.file.hash, text)
        await files.storeText(text, sourceID: sourceID)
        do {
            try await index.index(text, sourceID: sourceID, hash: satellite.file.hash)
        } catch {
            Self.logger.error("Indexing a source's text failed: \(error.localizedDescription, privacy: .public)")
        }
        return text
    }

    private func refreshPin(_ text: String, sourceID: String) async throws {
        if isPinned(sourceID) {
            try await offline.writeText(text, sourceID: sourceID)
        }
    }

    /// The source's `listenText` satellite, read only while the text it was prepared from is the
    /// source's text now (§3.5.30).
    func loadSourceListenableContent(sourceID: String) async throws -> StoredSourceListenableContent? {
        guard let satellites = await MobileSatellites.current() else { throw MobileCloudSourceTextError.missingRecord }
        guard let satellite = try await satellites.source(sourceID, matching: { $0 == "listenText" }) else { return nil }
        let narration = String(decoding: try await satellites.data(satellite), as: UTF8.self)
        return MobileListenText.content(narration: narration, file: satellite.file,
                                        canonicalText: try await loadSourceText(sourceID: sourceID))
    }

}

enum MobileCloudSourceTextError: LocalizedError {
    case missingRecord
    case missingSourceText
    case sourceStillProcessing

    var errorDescription: String? {
        switch self {
        case .missingRecord:
            return "This source has not synced to iCloud yet."
        case .missingSourceText:
            return "This source has no readable text here yet. ForeverLM on your Mac fetches and prepares it, then it arrives through iCloud."
        case .sourceStillProcessing:
            return "This source is still preparing readable text."
        }
    }
}
