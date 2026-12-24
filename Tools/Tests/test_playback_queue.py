"""Exercise actual iOS queue, playback handlers, shuffle and persistence with an offline file."""
from pathlib import Path
import subprocess
import tempfile
import unittest

from test_playback_song_switch import method

ROOT = Path(__file__).resolve().parents[2]

HARNESS = r'''
import Foundation

struct Song: Codable, Sendable {
    let id: Int
    var name = "sample"
    var artists = ["artist"]
    var album = "album"
    var durationMS = 230000
}
enum L10n {
    static func string(_ key: String) -> String { key }
    static func format(_ key: String, _ detail: String) -> String { key }
}
enum AppStorageLocations {
    static func downloadsDirectory(fileManager: FileManager) -> URL { fatalError() }
}
struct PlaybackSource { let url: URL; let bitrate: Int; let format: String; let quality: Int }
struct Download { let song: Song; let fileName: String; var id: Int { song.id }
    let bitrate = 192000; let format = "wav"; let quality = 1 }
enum AppFeatureAvailability { static let downloads = true }
enum Feature { case downloads }
struct Settings {
    let cookie = "test"
    let automaticCachePlaybackThreshold = 3, automaticCacheQuality = 1
    let automaticallyCachesFrequentlyPlayedSongs = true
    func isContentFeatureEnabled(_ feature: Feature) -> Bool { true }
}
final class Counter {
    var counts: [Int:Int] = [:]
    func recordPlayback(songID: Int) throws -> Int {
        counts[songID,default:0] += 1
        return counts[songID]!
    }
}
@MainActor final class Downloads {
    let database: Counter? = Counter()
    let settings = Settings()
    var errorMessage: String?
    var downloads: [Download] = []
    let storage: DownloadStorage
    var downloadedSongs: [Song] { downloads.map(\.song) }
    init(_ dir: URL) { storage = DownloadStorage(directoryURL:dir) }
    func contains(songID:Int) -> Bool { downloads.contains { $0.id == songID } }
    func isDownloading(songID:Int) -> Bool { false }
    func removeMissingDownload(songID:Int) { downloads.removeAll { $0.id == songID } }
    func start(_ song: Song, quality: Int) {
        // Replace only the network transfer. Keep real file installation and lookup.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! Data([1,2,3]).write(to:tmp)
        let file = try! storage.installDownloadedFile(from:tmp, songID:song.id, format:"wav", sourceURL:tmp)
        downloads.append(Download(song:song,fileName:file.fileName))
    }
    // RECORD
    // LOCAL
}
@MainActor final class API {
    var requests = 0
    var isOffline = false
    var onRequest: (() -> Void)?
    func songDetails(ids:[Int]) async throws -> [Song] {
        requests += 1
        onRequest?()
        if isOffline { throw URLError(.notConnectedToInternet) }
        try await Task.sleep(for:.milliseconds(20))
        return ids.reversed().map { Song(id:$0) }
    }
}
struct Session { func updateQueue(index: Int, count: Int) {} }
@MainActor final class Player {
    let api = API()
    let downloads: Downloads
    let settings = Settings()
    var playbackQueue = PlaybackQueue()
    var currentIndex: Int { playbackQueue.currentIndex }
    var isShuffled: Bool { playbackQueue.isShuffled }
    var listenTogetherDisplaySongIDs: [Int] { queue.map(\.id) }
    var queue: [Song] { playbackQueue.songs }
    var shuffle: PlaybackShuffle
    var collectionRequest: UUID?
    var collectionTask: Task<Void,Never>?
    var loadGeneration = 0, hits = 0
    var historySourceID: Int?
    var isHeartModeActive = false, hasRecordedCurrentStart = false, isAutoMixTransitioning = false
    var onListenTogetherQueueEdit: (() -> Void)?
    let nowPlayingSession = Session()
    func recordCurrentPlayback() {}
    func updateQueueModeIndicator(preferred: QueuePlaybackModeIndicator) {}
    func endPrivateRoaming() {}
    func persistSnapshot() {}
    func prepareAutoMixIfNeeded() {}
    init(_ downloads: Downloads, _ shuffle: PlaybackShuffle) {
        self.downloads = downloads; self.shuffle = shuffle
    }
    func loadCurrentSong(autoplay:Bool, reportsToRoom:Bool, queueChanged:Bool) async {
        loadGeneration += 1
        if let song = playbackQueue.currentSong, downloads.localPlaybackSource(songID:song.id) != nil {
            hits += 1
        }
    }
    // START
    // COMPLETE
}
struct Track {let id:Int}
struct Playlist {let id=7; let trackIDs=(1...1900).map(Track.init); let tracks=(1...100).map{Song(id:$0)}}
@MainActor final class View {
    var playlist: Playlist? = Playlist()
    var headerChanges = 0
    var playbackRequest: (id: UUID, fromHeader: Bool)? {
        didSet { if isPreparingPlayback != (oldValue?.fromHeader == true) { headerChanges += 1 } }
    }
    // PREPARING
    var playbackErrorMessage: String?
    let player: Player
    init(_ p:Player) {player=p}
    // HANDLER
    func tapHeader() async {await playAll(shuffled:false)}
    func tap() async {await playAll(shuffled:false,startingAt:Song(id:80))}
}
@main struct Checks {
    @MainActor static func main() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:dir)}
        let defaults=UserDefaults(suiteName:UUID().uuidString)!
        let s=PlaybackShuffle(defaults:defaults)
        let downloads=Downloads(dir)
        let song=Song(id:80)
        for i in 1...3 {
            downloads.recordPlayback(song)
            precondition(downloads.contains(songID:80) == (i == 3))
        }
        let ids=Array(1...1900)
        let p=Player(downloads,s)
        let view=View(p)
        let t=Date()
        await view.tap()
        print("Cached row 80, 1900 tracks, 100 loaded: requests before player",p.api.requests,
              "cache hits",p.hits,"elapsed ms",Date().timeIntervalSince(t)*1000)
        precondition(p.api.requests == 0 && p.hits == 1 && p.historySourceID == 7)
        await p.collectionTask?.value
        precondition(p.queue.map(\.id) == ids && p.api.requests == 18 && p.currentIndex == 79)
        p.api.isOffline=true
        p.api.requests=0
        await view.tap()
        precondition(p.api.requests == 0 && p.hits == 2 && view.playbackErrorMessage == nil)
        precondition(view.headerChanges == 0)
        let header = View(Player(downloads, s))
        await header.tapHeader()
        precondition(header.headerChanges == 2 && !header.isPreparingPlayback)
        print("PASS: tapping a row never toggles the collection play button")
        try await p.playCollection(ids:ids,displayed:[],startingAt:nil,sourceID:7,shuffled:true)
        precondition(p.playbackQueue.currentSong?.id == 80 && p.hits == 3 && p.api.requests == 0)
        print("PASS: threshold 3, local file, zero preflight calls, 1900-song expansion, offline replay")
        let q=Player(downloads,s)
        q.api.onRequest = { q.playbackQueue.insertNext(Song(id:9001)) }
        await View(q).tap()
        await q.collectionTask?.value
        precondition(q.queue.count == 101 && q.queue[80].id == 9001)
        print("PASS: a late page cannot overwrite an edited queue")
        let r=Player(downloads,s)
        try await r.playCollection(ids:ids,displayed:[],startingAt:song,sourceID:7,shuffled:true)
        await r.collectionTask?.value
        precondition(r.playbackQueue.currentSong?.id == 80)
        precondition(r.playbackQueue.persistedShuffleOrder.sorted() == Array(ids.indices))
        var links = Set<Int>()
        let songs = ids.map {Song(id:$0)}
        var queue=PlaybackQueue()
        for i in 0..<10 {
            let order=s.order(for:ids)
            precondition(order.sorted() == Array(ids.indices))
            links.insert(order[(order.firstIndex(of:0)! + 1) % ids.count])
            print("Shuffle round",i+1,"first 5",order.prefix(5).map{ids[$0]})
            s.remember(ids[order[0]])
            queue.replace(with:songs, startingAt:order.last!, shuffleOrder:order)
            let expected = queue.upcomingIndices(wraps:true).first!
            precondition(queue.nextIndex(wraps:true) == expected)
            precondition(queue.nextIndex(wraps:false) == nil)
            precondition(!queue.move(by:1,wraps:false))
            precondition(queue.move(by:1,wraps:true) && queue.currentIndex == expected)
            precondition(!order.suffix(20).contains(expected))
            precondition(queue.persistedShuffleOrder.sorted() == Array(ids.indices))
        }
        precondition(links.count > 1)
        for shuffled in [false, true] {
            queue.replace(with:Array(songs.prefix(8)), startingAt:0,
                          shuffleOrder:shuffled ? [0,5,4,2,1,6,7,3] : nil)
            for _ in 0..<20 {
                for wraps in [true, false] {
                    precondition(queue.nextIndex(wraps:wraps) == queue.upcomingIndices(wraps:wraps).first)
                }
                precondition(queue.move(by:1,wraps:true))
            }
        }
        print("PASS: next track matches Up Next with shuffle and repeat")
        for shuffled in [false, true] {
            let initial = [Song(id: 7), Song(id: 9), Song(id: 10)]
            queue.replace(with: initial, startingAt: 0, shuffleOrder: shuffled ? [0,2,1] : nil)
            queue.insertNext(Song(id: 7))
            queue.append(Song(id: 8))
            queue.append(contentsOf: [Song(id: 11)], origin: .automatic)
            var requests = queue
            requests.enqueueManual(Song(id: 27))
            requests.enqueueManual(Song(id: 28))
            requests.insertNext(Song(id: 26))
            let manualIDs = requests.upcomingIndices(wraps: false).prefix(4).map { requests.songs[$0].id }
            precondition(manualIDs == [26, 7, 27, 28])
            requests.clearManualUpcoming()
            precondition(requests.songs.map { $0.id } == [7, 9, 10, 11])
            let expected: [QueueOrigin] = [.manual, .collection, .collection, .manual, .automatic]
            precondition(queue.upcomingIndices(wraps: false).map { queue.origins[$0] } == expected)
            queue.moveUpcomingSongs(fromOffsets: IndexSet(integer: 3), toOffset: 1, wraps: false)
            let order = queue.upcomingIndices(wraps: false)
            precondition(order.map { queue.songs[$0].id } == (shuffled ? [7,8,10,9,11] : [7,8,9,10,11]))
            precondition(order.map { queue.origins[$0] } == [.manual,.manual,.collection,.collection,.automatic])
            precondition(queue.move(by: 1, wraps: false))
            queue.clearManualUpcoming()
            precondition(queue.currentSong?.id == 7 && queue.origins[queue.currentIndex] == .manual)
            precondition(queue.songs.count == 5 && queue.origins.count == 5)
            precondition(queue.upcomingIndices(wraps: false).map { queue.origins[$0] } == [.collection,.collection,.automatic])
            if shuffled { precondition(queue.persistedShuffleOrder.sorted() == Array(queue.songs.indices)) }
            let snapshot = PlaybackSnapshot(queue: queue.songs, currentIndex: queue.currentIndex, progress: 0,
                repeatMode: "off", isShuffled: shuffled, shuffledOrder: queue.persistedShuffleOrder,
                volume: 1, historySourceID: nil, heartModeEnabled: false, privateRoamingEnabled: false,
                autoplayEnabled: true, autoMixEnabled: false, queueModeIndicator: nil, origins: queue.origins)
            let decoded = try JSONDecoder().decode(PlaybackSnapshot.self, from: JSONEncoder().encode(snapshot))
            var replay = PlaybackQueue()
            replay.restore(songs: decoded.queue, currentIndex: decoded.currentIndex, isShuffled: decoded.isShuffled,
                           shuffledOrder: decoded.shuffledOrder, origins: decoded.origins)
            precondition(replay.origins == queue.origins && replay.nextIndex(wraps: false) == queue.nextIndex(wraps: false))
            replay.restore(songs: initial, currentIndex: 0, isShuffled: false, shuffledOrder: [], origins: [.manual])
            precondition(replay.origins == [.collection, .collection, .collection])
        }
        print("PASS: manual and automatic entries, duplicates, reorder, clear, persistence and legacy fallback")
        for i in 1...20 {s.remember(i)}
        let restored=PlaybackShuffle(defaults:defaults)
        for _ in 0..<100 {
            let order=restored.order(for:ids)
            precondition(order.prefix(5).allSatisfy{ids[$0] > 20})
        }
        precondition(s.order(for:[]).isEmpty)
        precondition(s.order(for:[1]) == [0])
        let mixed=s.order(for:[-1,3,3,5],keeping:2)
        precondition(mixed.first == 2 && mixed.sorted() == [0,1,2,3])
        print("PASS: 10 fresh shuffles, cycle boundaries, 20-track persisted history, duplicate entries, pinning")
        let persistence=PlaybackPersistence(defaults:defaults)
        let start=Date()
        for i in 0..<10 {
            persistence.save(PlaybackSnapshot(queue:songs,currentIndex:i,progress:0,repeatMode:"off",isShuffled:true,shuffledOrder:Array(songs.indices),volume:1,historySourceID:nil,heartModeEnabled:false,privateRoamingEnabled:false,autoplayEnabled:false,autoMixEnabled:false,queueModeIndicator:nil))
        }
        print("Snapshot submission avg ms",Date().timeIntervalSince(start)*100)
        precondition(persistence.load()?.currentIndex == 9)
        for _ in 0..<100 where defaults.data(forKey:"player.playbackSnapshot") == nil {
            try await Task.sleep(for:.milliseconds(10))
        }
        let saved=PlaybackPersistence(defaults:defaults).load()!
        precondition(saved.currentIndex == 9 && saved.origins == nil)
        persistence.save(saved)
        await Task.yield()
        persistence.clear()
        try await Task.sleep(for:.milliseconds(100))
        precondition(persistence.load() == nil)
        print("PASS: newest snapshot wins, pending saves cannot undo clear")
    }
}
'''


class PlaybackTests(unittest.TestCase):
    def test_playback(self):
        src = ROOT / "MeloX/Core"
        player = (src / "Playback/Session/PlayerStore.swift").read_text()
        view = (ROOT / "MeloX/Features/Playlist/PlaylistDetailView.swift").read_text()
        downloads = (src / "Downloads/DownloadStore.swift").read_text()
        code = HARNESS.replace("// RECORD", method(downloads, "    func recordPlayback("))
        code = code.replace("// LOCAL", method(downloads, "    func localPlaybackSource("))
        code = code.replace("// START", method(player, "    func playCollection("))
        code = code.replace("// COMPLETE", method(player, "    private func completeCollection("))
        code = code.replace("// PREPARING", method(view, "    private var isPreparingPlayback:").replace("private var", "var"))
        code = code.replace("// HANDLER", method(view, "    private func playAll("))
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            (path / "Checks.swift").write_text(code)
            subprocess.run(["swiftc", "-parse-as-library", path / "Checks.swift",
                            ROOT / "MeloXShared/Playback/PlaybackShuffle.swift",
                            src / "Playback/Queue/PlaybackQueue.swift",
                            src / "Playback/Queue/PagedPlayback.swift",
                            src / "Playback/Queue/PlaybackPersistence.swift",
                            src / "Downloads/DownloadStorage.swift",
                            "-o", path / "run"], check=True)
            subprocess.run([path / "run"], check=True)


if __name__ == "__main__":
    unittest.main()
