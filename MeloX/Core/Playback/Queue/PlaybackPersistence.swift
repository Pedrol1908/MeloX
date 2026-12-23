import Foundation

nonisolated struct PlaybackSnapshot: Codable, Sendable {
    let queue: [Song]
    let currentIndex: Int
    let progress: TimeInterval
    let repeatMode: String
    let isShuffled: Bool
    let shuffledOrder: [Int]
    let volume: Double
    let historySourceID: Int?
    let heartModeEnabled: Bool?
    let privateRoamingEnabled: Bool?
    let autoplayEnabled: Bool?
    let autoMixEnabled: Bool?
    let queueModeIndicator: String?
    var origins: [QueueOrigin]? = nil
}

@MainActor
final class PlaybackPersistence {
    private enum Key {
        static let snapshot = "player.playbackSnapshot"
    }

    private let defaults: UserDefaults
    private var revision = 0
    private var pending: PlaybackSnapshot?
    private var writeTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> PlaybackSnapshot? {
        if let pending { return pending }
        guard let data = defaults.data(forKey: Key.snapshot) else { return nil }
        return try? JSONDecoder().decode(PlaybackSnapshot.self, from: data)
    }

    func save(_ snapshot: PlaybackSnapshot) {
        revision &+= 1
        pending = snapshot
        guard writeTask == nil else { return }
        writeTask = Task { [weak self] in
            while let snapshot = self?.pending {
                let version = self?.revision
                let data = await Task.detached(priority: .utility) {
                    try? JSONEncoder().encode(snapshot)
                }.value
                guard !Task.isCancelled, let self else { return }
                guard version == self.revision else { continue }
                if let data { self.defaults.set(data, forKey: Key.snapshot) }
                self.pending = nil
            }
            self?.writeTask = nil
        }
    }

    func clear() {
        writeTask?.cancel()
        writeTask = nil
        pending = nil
        defaults.removeObject(forKey: Key.snapshot)
    }
}
