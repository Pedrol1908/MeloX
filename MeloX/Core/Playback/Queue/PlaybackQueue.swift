import Foundation

enum RepeatMode: String, CaseIterable, Identifiable {
    case off
    case all
    case one

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .off, .all: "repeat"
        case .one: "repeat.1"
        }
    }

    var accessibilityTitle: String {
        switch self {
        case .off: L10n.string("ui.player.repeat.off")
        case .all: L10n.string("ui.player.repeat.all")
        case .one: L10n.string("ui.player.repeat.one")
        }
    }
}

enum QueuePlaybackModeIndicator: String {
    case shuffle
    case repeatAll
    case repeatOne
    case autoplay
    case autoMix

    var systemImage: String {
        switch self {
        case .shuffle:
            "shuffle"
        case .repeatAll:
            "repeat"
        case .repeatOne:
            "repeat.1"
        case .autoplay:
            "infinity"
        case .autoMix:
            "circle.circle.fill"
        }
    }
}

/// Store provenance per occurrence. Duplicate songs can have different origins.
nonisolated enum QueueOrigin: Int, Codable, Sendable {
    case collection, manual, automatic
}

struct PlaybackQueue {
    private(set) var origins: [QueueOrigin] = []
    // Moving the playhead is safe during paging, editing the queue is not.
    private(set) var revision = 0
    private(set) var songs: [Song] = [] { didSet { revision &+= 1 } }
    private(set) var currentIndex = 0
    private(set) var isShuffled = false

    private var shuffledOrder: [Int] = [] { didSet { revision &+= 1 } }
    private var shuffledPosition = 0
    private var nextCycle: [Int]?

    // Stage the wrap while the last song is playing. Up Next, AutoMix and
    // manual skips must all agree on the same incoming track.
    private mutating func prepareNextCycle() {
        guard isShuffled, songs.count > 1, shuffledPosition == songs.count - 1 else {
            nextCycle = nil
            return
        }
        nextCycle = PlaybackShuffle.order(
            for: songs.map(\.id),
            recent: shuffledOrder.suffix(20).map { songs[$0].id }
        )
    }

    var currentSong: Song? {
        guard songs.indices.contains(currentIndex) else { return nil }
        return songs[currentIndex]
    }

    var persistedShuffleOrder: [Int] {
        shuffledOrder
    }

    // Called on the playback clock. Avoid materialising the entire queue
    // when only the next song is needed, including at a shuffle boundary.
    func nextIndex(wraps: Bool) -> Int? {
        guard songs.count > 1 else { return nil }
        if isShuffled {
            if shuffledPosition + 1 < shuffledOrder.count { return shuffledOrder[shuffledPosition + 1] }
            return wraps ? nextCycle?.first : nil
        }
        if currentIndex + 1 < songs.count { return currentIndex + 1 }
        return wraps ? 0 : nil
    }

    func upcomingIndices(wraps: Bool) -> [Int] {
        guard !songs.isEmpty else { return [] }
        if wraps, let nextCycle { return nextCycle.filter { $0 != currentIndex } }
        let order = isShuffled
            ? shuffledOrder
            : Array(songs.indices)
        let position = isShuffled
            ? shuffledPosition
            : currentIndex
        let nextPosition = min(position + 1, order.count)
        let remaining = Array(order.dropFirst(nextPosition))
        guard wraps, position > 0 else { return remaining }
        return remaining + Array(order.prefix(position))
    }

    mutating func restore(
        songs: [Song],
        currentIndex: Int,
        isShuffled: Bool,
        shuffledOrder: [Int],
        origins: [QueueOrigin]? = nil
    ) {
        self.songs = songs
        self.origins = origins.flatMap { $0.count == songs.count ? $0 : nil }
            ?? Array(repeating: .collection, count: songs.count)
        self.currentIndex = songs.isEmpty
            ? 0
            : min(max(currentIndex, 0), songs.count - 1)
        setShuffleOrder(isShuffled ? shuffledOrder : nil)
    }

    mutating func replace(with songs: [Song], startingAt index: Int, shuffleOrder: [Int]? = nil) {
        self.songs = songs
        origins = Array(repeating: .collection, count: songs.count)
        currentIndex = songs.isEmpty ? 0 : min(max(index, 0), songs.count - 1)
        setShuffleOrder(shuffleOrder)
    }

    mutating func select(index: Int) -> Bool {
        guard songs.indices.contains(index) else { return false }
        currentIndex = index
        alignShufflePosition()
        return true
    }

    mutating func move(by offset: Int, wraps: Bool) -> Bool {
        let order = isShuffled ? shuffledOrder : Array(songs.indices)
        guard !order.isEmpty else { return false }
        let position = isShuffled ? shuffledPosition : currentIndex
        if offset == 1, wraps, let nextCycle {
            shuffledOrder = nextCycle
            shuffledPosition = 0
            currentIndex = nextCycle[0]
            self.nextCycle = nil
            return true
        }
        var destination = position + offset
        if order.indices.contains(destination) {
            // Continue in the existing order.
        } else if wraps {
            destination = offset > 0 ? 0 : order.count - 1
        } else {
            return false
        }

        if isShuffled {
            shuffledPosition = destination
            currentIndex = order[destination]
            prepareNextCycle()
        } else {
            currentIndex = destination
        }
        return true
    }

    func canMove(by offset: Int, wraps: Bool) -> Bool {
        let order = isShuffled ? shuffledOrder : Array(songs.indices)
        guard !order.isEmpty else { return false }
        let position = isShuffled ? shuffledPosition : currentIndex
        return order.indices.contains(position + offset) || wraps
    }

    mutating func setShuffleOrder(_ order: [Int]?) {
        defer { prepareNextCycle() }
        guard let order, isValidShuffleOrder(order) else {
            isShuffled = false
            shuffledOrder = []
            shuffledPosition = 0
            return
        }
        isShuffled = true
        shuffledOrder = order
        shuffledPosition = order.firstIndex(of: currentIndex) ?? 0
    }

    mutating func append(_ song: Song) {
        append(contentsOf: [song], origin: .manual)
    }

    mutating func append(contentsOf newSongs: [Song], origin: QueueOrigin = .collection) {
        guard !newSongs.isEmpty else { return }
        let firstNewIndex = songs.count
        songs.append(contentsOf: newSongs)
        origins.append(contentsOf: repeatElement(origin, count: newSongs.count))
        guard isShuffled else { return }

        nextCycle = nil
        shuffledOrder.append(contentsOf: firstNewIndex..<songs.count)
    }

    /// Append after the existing manual requests, before resuming the original source.
    mutating func enqueueManual(_ song: Song) {
        let pending = upcomingIndices(wraps: false).prefix { origins[$0] == .manual }.count
        insertNext(song)
        if pending > 0 {
            moveUpcomingSongs(fromOffsets: IndexSet(integer: 0), toOffset: pending + 1, wraps: false)
        }
    }

    mutating func insertNext(_ song: Song) {
        guard !songs.isEmpty else {
            append(song)
            return
        }

        let insertionIndex = min(currentIndex + 1, songs.endIndex)
        songs.insert(song, at: insertionIndex)
        origins.insert(.manual, at: insertionIndex)

        guard isShuffled else { return }

        nextCycle = nil
        shuffledOrder = shuffledOrder.map { index in
            index >= insertionIndex ? index + 1 : index
        }
        let shuffledInsertionIndex = min(
            shuffledPosition + 1,
            shuffledOrder.endIndex
        )
        shuffledOrder.insert(
            insertionIndex,
            at: shuffledInsertionIndex
        )
    }

    mutating func moveUpcomingSongs(
        fromOffsets source: IndexSet,
        toOffset destination: Int,
        wraps: Bool
    ) {
        if wraps, let nextCycle {
            let positions = nextCycle.indices.filter { nextCycle[$0] != currentIndex }
            let reordered = moved(
                positions.map { nextCycle[$0] }, fromOffsets: source, toOffset: destination
            )
            var updated = nextCycle
            for (position, index) in zip(positions, reordered) { updated[position] = index }
            self.nextCycle = updated
            revision &+= 1
            return
        }
        if isShuffled {
            var positions = Array(
                shuffledOrder.indices.dropFirst(
                    min(shuffledPosition + 1, shuffledOrder.count)
                )
            )
            if wraps, shuffledPosition > 0 {
                positions.append(
                    contentsOf: shuffledOrder.indices.prefix(
                        shuffledPosition
                    )
                )
            }
            let upcomingOrder = moved(
                positions.map { shuffledOrder[$0] },
                fromOffsets: source,
                toOffset: destination
            )
            for (position, songIndex) in zip(
                positions,
                upcomingOrder
            ) {
                shuffledOrder[position] = songIndex
            }
            return
        }

        var positions = Array(
            songs.indices.dropFirst(
                min(currentIndex + 1, songs.count)
            )
        )
        if wraps, currentIndex > 0 {
            positions.append(
                contentsOf: songs.indices.prefix(currentIndex)
            )
        }
        let upcomingOrigins = moved(
            positions.map { origins[$0] }, fromOffsets: source, toOffset: destination
        )
        for (position, origin) in zip(positions, upcomingOrigins) { origins[position] = origin }
        let upcomingSongs = moved(
            positions.map { songs[$0] },
            fromOffsets: source,
            toOffset: destination
        )
        for (position, song) in zip(positions, upcomingSongs) {
            songs[position] = song
        }
    }

    /// Remove only manual items that have yet to play, retaining the exact current occurrence.
    mutating func clearManualUpcoming() {
        let removed = Set(upcomingIndices(wraps: false).filter { origins[$0] == .manual })
        guard !removed.isEmpty else { return }
        let keep = songs.indices.filter { !removed.contains($0) }
        let remap = Dictionary(uniqueKeysWithValues: keep.enumerated().map { ($1, $0) })
        guard let current = remap[currentIndex] else { return }
        let order = isShuffled ? shuffledOrder.compactMap { remap[$0] } : nil
        let retainedSongs = keep.map { songs[$0] }
        let retainedOrigins = keep.map { origins[$0] }
        songs = retainedSongs
        origins = retainedOrigins
        currentIndex = current
        setShuffleOrder(order)
    }

    private mutating func alignShufflePosition() {
        guard isShuffled else { return }
        if let position = shuffledOrder.firstIndex(of: currentIndex) {
            shuffledPosition = position
            prepareNextCycle()
        } else {
            setShuffleOrder(nil)
        }
    }

    private func isValidShuffleOrder(_ order: [Int]) -> Bool {
        order.count == songs.count && Set(order) == Set(songs.indices)
    }

    private func moved<Element>(
        _ elements: [Element],
        fromOffsets source: IndexSet,
        toOffset destination: Int
    ) -> [Element] {
        let validSource = source
            .filter(elements.indices.contains)
            .sorted()
        guard !validSource.isEmpty else { return elements }

        var result = elements
        let movingElements = validSource.map { elements[$0] }
        for index in validSource.reversed() {
            result.remove(at: index)
        }

        let removedBeforeDestination = validSource.filter {
            $0 < destination
        }.count
        let insertionIndex = min(
            max(destination - removedBeforeDestination, 0),
            result.count
        )
        result.insert(contentsOf: movingElements, at: insertionIndex)
        return result
    }
}
