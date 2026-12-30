import Foundation
import Accelerate
import OSLog

/// In-memory nearest-neighbour index over source chunk embeddings.
///
/// Chunk search reads every vector from memory here; reading them from SQLite on every
/// query would be 1.2 GB of reads at 617,000 chunks (2026-12-30).
///
/// An approximate index (HNSW) buys nothing at this scale: exact brute force costs no
/// recall, no index build, no on-disk store to keep in sync, and no third-party
/// dependency.
///
/// Vectors are held as one contiguous row-major matrix of half-precision floats, half the
/// memory of `Float`, and widened a block at a time while they are scored. Rows are
/// L2-normalized at load, which makes the dot product exactly cosine similarity. Half
/// precision moves a score by less than 0.0001 (made-up vectors with this model's narrow
/// spread of scores, 150,000 x 512): of the best 120 chunks, at least 119 stay. A byte
/// a value would halve the memory again, and lose about 4 of the 120.
///
/// Not thread-safe by itself — it is owned by the `StorageService` actor, which
/// serializes all access.
final class SourceVectorIndex {
    private let dimensions: Int
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ForeverLM", category: "SourceVectorIndex")

    /// Row-major `rowCount x dimensions`, L2-normalized rows of IEEE half-precision bits.
    /// `UInt16`, since Swift's `Float16` does not exist on an Intel Mac.
    private var matrix: [UInt16] = []
    /// Chunk embedding id for each row, parallel to `matrix`.
    private var ids: [String] = []
    /// Owning source id for each row, parallel to `ids`.
    ///
    /// Held rather than parsed on demand so a scoped search can reject a row
    /// with one set lookup. Re-deriving the source from 90k chunk ids per
    /// query would cost more than the matrix multiply the search is built
    /// around. Empty string for a chunk id that does not parse, which simply
    /// never matches a caller's allow-set. The rows of one source share one string.
    private var sourceIDs: [String] = []
    /// Sources currently represented, so a re-embed can skip the O(n) removal scan
    /// when the source isn't in the index yet (the common case while backfilling).
    private var presentSources: Set<String> = []

    private var isLoaded = false
    /// One row on its way in, so that adding one makes no array.
    private var incoming: [Float]
    private var incomingHalf: [UInt16]

    init(dimensions: Int) {
        self.dimensions = dimensions
        incoming = [Float](repeating: 0, count: dimensions)
        incomingHalf = [UInt16](repeating: 0, count: dimensions)
    }

    var rowCount: Int { ids.count }

    /// Drop the index so the next search rebuilds it from SQLite.
    func invalidate() {
        matrix = []
        ids = []
        sourceIDs = []
        presentSources = []
        isLoaded = false
    }

    /// Build from the store. `read` hands over each chunk's vector in turn, so the vectors
    /// are never all in memory a second time: as a dictionary of arrays they were 1.2 GB
    /// more at 617,000 chunks. Rows with the wrong dimension are skipped rather than
    /// corrupting the matrix stride. Left unloaded when there is nothing to read, or when
    /// reading fails.
    func load(
        expectedRows: Int,
        sourceIDForChunk: @escaping (String) -> String?,
        read: ((_ id: String, _ vector: UnsafeBufferPointer<Float>) -> Void) throws -> Void
    ) rethrows {
        invalidate()
        matrix.reserveCapacity((expectedRows + Self.spareRows) * dimensions)
        ids.reserveCapacity(expectedRows)
        sourceIDs.reserveCapacity(expectedRows)
        do {
            try read { id, vector in
                append(id: id, vector: vector, sourceIDForChunk: sourceIDForChunk)
            }
        } catch {
            invalidate()
            throw error
        }
        guard !ids.isEmpty else {
            invalidate()
            return
        }
        isLoaded = true
        logger.info("Loaded \(self.ids.count) chunk vectors into memory (\(self.matrix.capacity * 2 / 1_048_576) MB)")
    }

    /// Rows of room kept past the ones held (16 MB at 512 dimensions), so a source that
    /// gains text does not move the matrix.
    static let spareRows = 16_384

    /// How many rows the matrix has memory for.
    var reservedRows: Int { matrix.capacity / dimensions }

    /// Replace a source's rows. The matrix stays where it is: at 617,000 rows it is 0.6 GB,
    /// and a copy made for every source saved (of twice that, then) had the app at 5 GB
    /// while a library's talks got their slides (2026-12-29). The order of the rows carries no meaning.
    func replace(
        sourceID: String,
        chunks: [(chunkId: String, vector: [Float])],
        sourceIDForChunk: (String) -> String?
    ) {
        guard isLoaded else { return }

        if presentSources.contains(sourceID) {
            removeRows(ids.indices.filter { sourceIDs[$0] == sourceID })
            presentSources.remove(sourceID)
        }

        // Left to itself, an array that runs out of room doubles.
        let needed = (ids.count + chunks.count) * dimensions
        if matrix.capacity < needed {
            matrix.reserveCapacity(needed + Self.spareRows * dimensions)
        }
        for chunk in chunks {
            chunk.vector.withUnsafeBufferPointer {
                append(id: chunk.chunkId, vector: $0, sourceIDForChunk: sourceIDForChunk)
            }
        }
    }

    /// Takes out `rows`, given in ascending order, by moving the last row into each one's
    /// place. From the back, so the last row is never one still to go.
    private func removeRows(_ rows: [Int]) {
        for row in rows.reversed() {
            let last = ids.count - 1
            if row != last {
                matrix.withUnsafeMutableBufferPointer { buffer in
                    guard let base = buffer.baseAddress else { return }
                    base.advanced(by: row * dimensions)
                        .update(from: base.advanced(by: last * dimensions), count: dimensions)
                }
                ids[row] = ids[last]
                sourceIDs[row] = sourceIDs[last]
            }
            matrix.removeLast(dimensions)
            ids.removeLast()
            sourceIDs.removeLast()
        }
    }

    private func append(id: String, vector: UnsafeBufferPointer<Float>, sourceIDForChunk: (String) -> String?) {
        guard vector.count == dimensions, let origin = vector.baseAddress,
              var inverseNorm = Self.inverseNorm(vector) else { return }
        vDSP_vsmul(origin, 1, &inverseNorm, &incoming, 1, vDSP_Length(dimensions))
        incoming.withUnsafeMutableBufferPointer { full in
            incomingHalf.withUnsafeMutableBufferPointer { half in
                var from = Self.buffer(full.baseAddress!, rows: 1, columns: dimensions)
                var to = Self.buffer(half.baseAddress!, rows: 1, columns: dimensions)
                _ = vImageConvert_PlanarFtoPlanar16F(&from, &to, vImage_Flags(kvImageDoNotTile))
            }
        }
        matrix.append(contentsOf: incomingHalf)
        ids.append(id)
        sourceIDs.append(sourceIDForChunk(id).map { presentSources.insert($0).memberAfterInsert } ?? "")
    }

    private static func buffer<Value>(_ data: UnsafeMutablePointer<Value>, rows: Int, columns: Int) -> vImage_Buffer {
        vImage_Buffer(
            data: data, height: vImagePixelCount(rows), width: vImagePixelCount(columns),
            rowBytes: columns * MemoryLayout<Value>.stride
        )
    }

    /// Widens `rows` rows of half-precision values that lie one after the other.
    private static func widen(_ half: UnsafePointer<UInt16>, rows: Int, columns: Int, into full: UnsafeMutablePointer<Float>) {
        var from = buffer(UnsafeMutablePointer(mutating: half), rows: rows, columns: columns)
        var to = buffer(full, rows: rows, columns: columns)
        _ = vImageConvert_Planar16FtoPlanarF(&from, &to, vImage_Flags(kvImageDoNotTile))
    }

    /// One over a vector's length, or nil if it has none.
    private static func inverseNorm(_ vector: UnsafeBufferPointer<Float>) -> Float? {
        guard let origin = vector.baseAddress else { return nil }
        var normSq: Float = 0
        vDSP_svesq(origin, 1, &normSq, vDSP_Length(vector.count))
        guard normSq > 0, normSq.isFinite else { return nil }
        return 1.0 / normSq.squareRoot()
    }

    /// L2-normalize a vector, or nil if it has zero magnitude. Normalizing both the
    /// rows and the query is what lets the search use a plain matrix-vector product
    /// and still get exact cosine similarity.
    ///
    /// The scaling is done through an explicit mutable buffer pointer rather than
    /// passing the array as both an input and an `inout` argument in one call, which
    /// would be overlapping access.
    private static func l2Normalized(_ vector: [Float]) -> [Float]? {
        guard var inverseNorm = vector.withUnsafeBufferPointer(Self.inverseNorm) else { return nil }
        var row = vector
        row.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            vDSP_vsmul(base, 1, &inverseNorm, base, 1, vDSP_Length(buffer.count))
        }
        return row
    }

    /// Rows scored at a time by one core: 1 MB once widened, which stays in its cache.
    private static let blockRows = 512
    /// Rows one core takes before it asks for more. Fewer rows than two of these are
    /// scored where the caller is.
    private static let stripRows = 16 * blockRows

    /// The dot product of each row with each query: `queries` is `dimensions x queryCount`,
    /// the result one line of `queryCount` scores a row. `rows` nil means every row.
    func scores(ofRows rows: [Int]? = nil, queries: [Float], queryCount: Int) -> [Float] {
        let count = rows?.count ?? ids.count, dimensions = self.dimensions
        guard count > 0, queryCount > 0, queries.count == dimensions * queryCount else { return [] }
        return [Float](unsafeUninitializedCapacity: count * queryCount) { scores, initialized in
            guard let target = scores.baseAddress else { return }
            matrix.withUnsafeBufferPointer { matrix in
                queries.withUnsafeBufferPointer { queries in
                    guard let origin = matrix.baseAddress, let query = queries.baseAddress else { return }
                    func score(strip: Int) {
                        let widened = UnsafeMutablePointer<Float>.allocate(capacity: Self.blockRows * dimensions)
                        defer { widened.deallocate() }
                        let end = min((strip + 1) * Self.stripRows, count)
                        for start in stride(from: strip * Self.stripRows, to: end, by: Self.blockRows) {
                            let height = min(Self.blockRows, end - start)
                            if let rows {
                                for offset in 0..<height {
                                    Self.widen(
                                        origin + rows[start + offset] * dimensions, rows: 1, columns: dimensions,
                                        into: widened + offset * dimensions
                                    )
                                }
                            } else {
                                Self.widen(origin + start * dimensions, rows: height, columns: dimensions, into: widened)
                            }
                            // vDSP_mmul rather than cblas_sgemm: the classic CBLAS interface is
                            // deprecated and its ILP64 replacement would force new-LAPACK
                            // compile flags on the whole target.
                            vDSP_mmul(
                                widened, 1, query, 1, target + start * queryCount, 1,
                                vDSP_Length(height), vDSP_Length(queryCount), vDSP_Length(dimensions)
                            )
                        }
                    }
                    let strips = (count + Self.stripRows - 1) / Self.stripRows
                    if strips < 3 {
                        for strip in 0..<strips { score(strip: strip) }
                    } else {
                        DispatchQueue.concurrentPerform(iterations: strips, execute: score(strip:))
                    }
                }
            }
            initialized = count * queryCount
        }
    }

    /// Exact top-K by cosine similarity. Every row is scored, then a bounded partial
    /// selection — no full sort of the score vector.
    ///
    /// `allowedSources` restricts the search to a subset of the library, for
    /// callers ranking within an already-chosen set (a chat's attached
    /// sources, a Notebook's pool). It has to be applied *before* selection,
    /// not after: this returns a global top-K, so filtering the results of an
    /// unrestricted search would leave a 71-source subset almost entirely
    /// unrepresented — its chunks never make the buffer in the first place.
    /// Scoring only the requested rows is also far cheaper than multiplying
    /// the whole corpus to then throw 97% of it away.
    func search(
        queryVector: [Float],
        topK: Int,
        threshold: Float,
        allowedSources: Set<String>? = nil,
        excludedSources: Set<String> = []
    ) -> [(id: String, score: Float)] {
        guard isLoaded, !ids.isEmpty, queryVector.count == dimensions, topK > 0 else { return [] }
        guard let query = Self.l2Normalized(queryVector) else { return [] }

        // When scoped, only the requested rows are scored. `selectedRows` maps a score's
        // position back to the row it came from; nil means every row in order.
        let selectedRows = allowedSources.map { allowed in
            ids.indices.filter { row in
                allowed.contains(sourceIDs[row]) && !excludedSources.contains(sourceIDs[row])
            }
        }
        let rows = selectedRows?.count ?? ids.count
        guard rows > 0 else { return [] }
        let scores = self.scores(ofRows: selectedRows, queries: query, queryCount: 1)

        // Bounded partial selection rather than sorting every hit. The similarity
        // threshold is effectively zero (mean-pooled contextual vectors are anisotropic,
        // so even unrelated text scores ~0.8), which means nearly every row "passes" and
        // a full sort of 90k hits would dominate the query. Instead keep a small buffer
        // and raise a running cutoff to the k-th best once it fills, so the vast majority
        // of rows are rejected by a single float compare.
        var hits: [(id: String, score: Float)] = []
        let bufferLimit = max(topK * 2, 32)
        hits.reserveCapacity(bufferLimit)
        var cutoff = threshold

        func compact() {
            hits.sort { lhs, rhs in
                if lhs.score == rhs.score { return lhs.id < rhs.id }
                return lhs.score > rhs.score
            }
            if hits.count > topK { hits.removeLast(hits.count - topK) }
            if hits.count == topK, let last = hits.last { cutoff = max(cutoff, last.score) }
        }

        for position in 0..<rows where scores[position] >= cutoff {
            let row = selectedRows?[position] ?? position
            guard !excludedSources.contains(sourceIDs[row]) else { continue }
            hits.append((id: ids[row], score: scores[position]))
            if hits.count >= bufferLimit { compact() }
        }
        compact()
        return hits
    }

    /// The unit-length mean of each requested source's chunk rows: one vector
    /// standing for what the source is about. A source with no rows is absent
    /// from the result. One pass over the row list, whatever the set's size.
    func centroids(forSources requested: Set<String>) -> [String: [Float]] {
        guard isLoaded, !requested.isEmpty else { return [:] }
        var sums: [String: [Float]] = [:]
        var widened = [Float](repeating: 0, count: dimensions)
        for row in ids.indices where requested.contains(sourceIDs[row]) {
            let sourceID = sourceIDs[row]
            var sum = sums[sourceID] ?? [Float](repeating: 0, count: dimensions)
            matrix.withUnsafeBufferPointer { rows in
                guard let origin = rows.baseAddress else { return }
                Self.widen(origin + row * dimensions, rows: 1, columns: dimensions, into: &widened)
            }
            sum.withUnsafeMutableBufferPointer { sum in
                guard let target = sum.baseAddress else { return }
                vDSP_vadd(target, 1, widened, 1, target, 1, vDSP_Length(dimensions))
            }
            sums[sourceID] = sum
        }
        return sums.compactMapValues(Self.l2Normalized)
    }

    /// Each allowed source's best chunk score against any of `queries`, with
    /// the index of the query that produced it. One matrix-matrix multiply
    /// scores every allowed row against every query at once, so ten queries
    /// cost one pass over the rows rather than ten.
    ///
    /// Unlike `search`, nothing is cut to a top-K: the caller wants a score for
    /// every allowed source, and ranks them itself. The allowed set is usually
    /// most of the library (everything not yet opened), so the whole matrix is
    /// scored and the filter applied to the scores; gathering the
    /// allowed rows first would save next to nothing.
    func bestSourceScores(
        queries: [[Float]],
        allowedSources: Set<String>
    ) -> [String: (score: Float, query: Int)] {
        let normalized = queries.map { $0.count == dimensions ? Self.l2Normalized($0) : nil }
        let usable = normalized.indices.filter { normalized[$0] != nil }
        guard isLoaded, !ids.isEmpty, !usable.isEmpty, !allowedSources.isEmpty else { return [:] }
        let rowCount = ids.count

        // queryMatrix is dims x q row-major, so column j is query usable[j].
        let queryCount = usable.count
        var queryMatrix = [Float](repeating: 0, count: dimensions * queryCount)
        for (column, queryIndex) in usable.enumerated() {
            guard let query = normalized[queryIndex] else { continue }
            for dimension in 0..<dimensions {
                queryMatrix[dimension * queryCount + column] = query[dimension]
            }
        }

        let scores = self.scores(queries: queryMatrix, queryCount: queryCount)

        var best: [String: (score: Float, query: Int)] = [:]
        for row in 0..<rowCount where allowedSources.contains(sourceIDs[row]) {
            let sourceID = sourceIDs[row]
            for column in 0..<queryCount {
                let score = scores[row * queryCount + column]
                if let current = best[sourceID], current.score >= score { continue }
                best[sourceID] = (score, usable[column])
            }
        }
        return best
    }
}

/// Process-wide owner of the chunk vector index.
///
/// The index is ~0.6 GB (617,000 chunks, 2026-12-30), and both the in-app search and the MCP tools
/// need it. They reach storage by different routes — `StorageService` for the app, a
/// separate `KnowledgeStore` for MCP — so an index owned by either one would leave the
/// other re-reading every vector from SQLite on every query, which is precisely the
/// slow path `SourceVectorIndex` exists to remove. Holding it here means one copy, one
/// build, and the same search cost from both surfaces. It also removes a latent hazard:
/// `StorageService` is constructed in several places, and a per-instance index would let
/// a second instance quietly build a second copy.
///
/// Access is serialized with a lock rather than by making this an actor: `SourceVectorIndex`
/// is not thread-safe, and the callers include synchronous paths that have no `await` to
/// spend. Never touch this from the main actor — the first access loads every vector
/// from SQLite.
final class SharedSourceVectorIndex: @unchecked Sendable {
    static let shared = SharedSourceVectorIndex()

    private let lock = AppLock()
    private var index: SourceVectorIndex?
    private var indexDimensions: Int?
    private var indexStorePath: String?

    private init() {}

    /// Run `body` against the shared index, rebuilding it if the embedding dimensions or
    /// the backing database changed since it was created.
    ///
    /// Keying on `storePath` is what keeps a single shared index honest: the app only
    /// ever opens one knowledge.db, but tests open a fresh temporary one per case, and an
    /// index that outlived its database would answer queries with another store's
    /// vectors. Rebuilding on a path change costs nothing in the app and makes the
    /// process-wide cache safe everywhere else.
    func withIndex<T>(storePath: String, dimensions: Int, _ body: (SourceVectorIndex) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        if index == nil || indexDimensions != dimensions || indexStorePath != storePath {
            index = SourceVectorIndex(dimensions: dimensions)
            indexDimensions = dimensions
            indexStorePath = storePath
        }
        return body(index!)
    }
}
