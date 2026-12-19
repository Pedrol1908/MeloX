import Foundation

/// Keep the full playlist order even when only its first page is visible.
/// Map playlist positions (not song IDs) so repeated entries survive paging.
@MainActor
struct PagedPlayback {
    let ids: [Int]
    let order: [Int]?
    let start: Int
    private var known: [Int: Song] = [:]

    init(ids: [Int], displayed: [Song], downloaded: [Song], selected: Song?,
         shuffle: PlaybackShuffle?, offline: Bool) {
        let requested = ids.isEmpty ? displayed.map(\.id) : ids
        let local = Set(downloaded.map(\.id))
        let available = offline && selected == nil ? requested.filter(local.contains) : []
        let tracks = available.isEmpty ? requested : available
        self.ids = tracks
        let pinned = selected.flatMap { tracks.firstIndex(of: $0.id) }
        order = shuffle?.order(for: tracks, keeping: pinned)
        start = pinned ?? order?.first ?? 0
        add(downloaded)
        add(displayed)
        if let selected { add([selected]) }
    }

    mutating func add(_ songs: [Song]) {
        for song in songs { known[song.id] = song }
    }

    var missingStartID: Int? {
        guard ids.indices.contains(start), known[ids[start]] == nil else { return nil }
        return ids[start]
    }

    var missingIDs: [Int] {
        let positions = order ?? Array(ids.indices)
        let first = positions.firstIndex(of: start) ?? 0
        return (positions.dropFirst(first) + positions.prefix(first)).compactMap {
            known[ids[$0]] == nil ? ids[$0] : nil
        }
    }

    struct Page {
        let positions: [Int]
        let songs: [Song]
        let order: [Int]?
        let index: Int
    }

    func page(current: Int? = nil, played: [Int] = []) -> Page? {
        let positions = ids.indices.filter { known[ids[$0]] != nil }
        guard !positions.isEmpty else { return nil }
        let indices = Dictionary(uniqueKeysWithValues: positions.enumerated().map { ($1, $0) })
        let mapped = order.map { order in
            // A skip during paging should not send already-played songs back
            // into Up Next when the missing positions become available.
            let consumed = Set(played)
            return (played + order.filter { !consumed.contains($0) }).compactMap { indices[$0] }
        }
        return Page(
            positions: positions,
            songs: positions.compactMap { known[ids[$0]] },
            order: mapped,
            index: indices[current ?? start] ?? mapped?.first ?? 0
        )
    }
}
