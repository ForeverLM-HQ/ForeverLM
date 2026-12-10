import Foundation

// MARK: - Order keys that move as little as possible

/// Fractional keys (§3.5.8 `orderKey`) for a list in a new order, changing as few as possible: the
/// longest run of items whose keys already ascend in the new order keeps them, and each other item
/// gets a key between its neighbours. Moving one item rewrites one key, so a reorder sends one record.
enum OrderKeyPlanner {
    /// The new key of each item that needs one, by id. `ordered` is the list in its new order with each
    /// item's current key, if any.
    static func plan(_ ordered: [(id: String, key: String?)]) -> [String: String] {
        let keys = ordered.map { $0.key.flatMap { FractionalIndex.isValid($0) ? $0 : nil } }
        let kept = Set(longestAscending(keys))
        var result: [String: String] = [:]
        var index = 0
        while index < ordered.count {
            guard !kept.contains(index) else { index += 1; continue }
            // A run of items to key, between the kept keys around it.
            var end = index
            while end < ordered.count, !kept.contains(end) { end += 1 }
            let lower = (0..<index).reversed().first { kept.contains($0) }.flatMap { keys[$0] }
                ?? (0..<index).reversed().compactMap { result[ordered[$0].id] }.first
            let upper = end < ordered.count ? keys[end] : nil
            let fresh = (try? FractionalIndex.keys(between: lower, and: upper, count: end - index)) ?? []
            for (offset, key) in fresh.enumerated() { result[ordered[index + offset].id] = key }
            index = end
        }
        return result
    }

    /// The positions of a longest strictly ascending run of keys (nil keys never take part).
    private static func longestAscending(_ keys: [String?]) -> [Int] {
        var tails: [Int] = []
        var previous = Array(repeating: -1, count: keys.count)
        for (index, key) in keys.enumerated() {
            guard let key else { continue }
            var low = 0, high = tails.count
            while low < high {
                let middle = (low + high) / 2
                if let held = keys[tails[middle]], held < key { low = middle + 1 } else { high = middle }
            }
            previous[index] = low > 0 ? tails[low - 1] : -1
            if low == tails.count { tails.append(index) } else { tails[low] = index }
        }
        var run: [Int] = []
        var cursor = tails.last ?? -1
        while cursor >= 0 {
            run.append(cursor)
            cursor = previous[cursor]
        }
        return run.reversed()
    }
}
