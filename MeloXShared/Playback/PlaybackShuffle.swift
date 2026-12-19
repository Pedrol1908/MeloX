import Foundation

/// The saved queue is for resuming playback only. Each new shuffle is a local
/// permutation of queue positions, including repeated IDs and local tracks.
@MainActor
final class PlaybackShuffle {
    private static let historyLimit = 20
    private let defaults: UserDefaults
    private let historyKey = "playback.recentShuffleStarts"
    private var recent: [Int]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        recent = defaults.array(forKey: historyKey) as? [Int] ?? []
    }

    func remember(_ id: Int) {
        guard recent.last != id else { return }
        recent.removeAll { $0 == id }
        recent = Array(recent.suffix(Self.historyLimit - 1)) + [id]
        defaults.set(recent, forKey: historyKey)
    }

    func order(for ids: [Int], keeping current: Int? = nil) -> [Int] {
        Self.order(for: ids, keeping: current, recent: recent)
    }

    nonisolated static func order(for ids: [Int], keeping current: Int? = nil, recent: [Int]) -> [Int] {
        let pinned = current.flatMap { ids.indices.contains($0) ? $0 : nil }
        var order = ids.indices.filter { $0 != pinned }
        order.shuffle()

        // Leave a choice even on short playlists. Only move recently heard
        // tracks out of the opening, so they still get a turn in this cycle.
        let avoid = Set(recent.suffix(min(20, order.count / 2)))
        if !avoid.isEmpty {
            var opening = 0
            for i in order.indices where !avoid.contains(ids[order[i]]) {
                order.swapAt(opening, i)
                opening += 1
                if opening == 5 { break }
            }
            if opening == 0, let last = recent.last,
               let next = order.firstIndex(where: { ids[$0] != last }) {
                order.swapAt(0, next)
            }
        }
        if let pinned { order.insert(pinned, at: 0) }
        return order
    }
}
