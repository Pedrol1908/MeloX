#if DEBUG && targetEnvironment(simulator)
import SwiftUI

/// Runs only in the disposable simulator job. The host captures the entire
/// display, including the sheet, before advancing to the next state.
@MainActor
struct ListeningPreviewProbe: View {
    @Environment(PlayerStore.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var library
    @Environment(DownloadStore.self) private var downloads
    @Environment(LyricsStore.self) private var lyrics
    @State private var screen = 0

    var body: some View {
        ZStack {
            switch screen {
            case 1: NowPlayingView(initialPage: .lyrics)
            case 2: NowPlayingView(initialPage: .queue)
            case 3:
                NavigationStack {
                    PlaylistDetailView(toplist: PlaylistRouteContext(MeloXDesignPreview.toplist))
                }
            case 4: NowPlayingView()
            default: Color.black
            }
        }
        .task { await run() }
    }

    private func run() async {
        settings.lyricsStyle = .appleMusic
        settings.appleMusicLyricsInterfaceAutoHideDelay = 15
        settings.automaticallyCachesFrequentlyPlayedSongs = true
        settings.automaticCachePlaybackThreshold = 3
        await player.restore()
        await lyrics.load(for: player.currentSong)
        for song in MeloXDesignPreview.songs.reversed() { library.recordRecentlyPlayed(song) }
        let tracks = Array(MeloXDesignPreview.toplist.tracks.prefix(3))
        downloads.start(tracks, quality: .standard)
        screen = 1
        await capture("scrub")
        log("Progress before release \(player.progress)")
        screen = 2
        await capture("queue")
        await capture("history")
        for _ in 0..<60 where !tracks.allSatisfy({ downloads.contains(songID: $0.id) }) {
            try? await Task.sleep(for: .milliseconds(250))
        }
        log("Downloaded \(downloads.downloadedSongs.count) playlist tracks")
        screen = 3
        await capture("downloads")

        let song = Song(id: 80, name: "Local fixture", artists: [], durationMS: 12000)
        for i in 1...3 {
            downloads.recordPlayback(song)
            log("Recorded play \(i), downloading \(downloads.isDownloading(songID: 80)), local \(downloads.contains(songID: 80))")
        }
        for _ in 0..<60 where !downloads.contains(songID: 80) {
            try? await Task.sleep(for: .milliseconds(250))
        }
        log("Local file \(downloads.localPlaybackSource(songID: 80)?.url.isFileURL == true)")
        if let error = downloads.errorMessage { log("Download error \(error)") }
        if downloads.contains(songID: 80) {
            let ids = Array(1...1900)
            let displayed = ids.prefix(100).map { Song(id: $0, name: "Local fixture", artists: [], durationMS: 12000) }
            for i in 1...2 {
                let start = Date()
                do {
                    try await player.playCollection(ids: ids, displayed: displayed, startingAt: song,
                                                    sourceID: 7, shuffled: i == 2)
                } catch { log("Playback error \(error)") }
                log("Replay \(i) playing \(player.isPlaying), local \(player.isPlayingLocalFile), start ms \(Int(Date().timeIntervalSince(start)*1000))")
                try? await Task.sleep(for: .seconds(1.5))
                log("Replay \(i) progress \(player.estimatedProgress())")
            }
        }

        if tracks.allSatisfy({ downloads.contains(songID: $0.id) }) {
            await player.play(tracks[0], in: tracks)
            let expected = player.unplayedQueueIndices.map { player.queue[$0].id }
            if let id = expected.last, let target = tracks.first(where: { $0.id == id }) {
                await player.replayFromHistory(target)
                let remaining = player.unplayedQueueIndices.map { player.queue[$0].id }
                log("Promoted existing \(player.currentSong?.id == id && remaining == Array(expected.dropLast()) && player.queue.count == 3)")
                await player.replayFromHistory(song)
                log("Inserted replay \(player.currentSong?.id == song.id && player.queue.count == 4 && player.isPlayingLocalFile)")
                await player.next()
                log("Returned to queue \(player.currentSong?.id == remaining.first && player.isPlayingLocalFile)")
            }
            screen = 4
            await capture("local")
        }
        log("DONE")
    }

    private func capture(_ name: String) async {
        try? await Task.sleep(for: .seconds(2.2))
        log("Capture \(name)")
        await Self.waitForCapture(name)
    }

    static func waitForCapture(_ name: String) async {
        let marker = URL.documentsDirectory.appending(path: name + ".done")
        for _ in 0..<300 {
            if FileManager.default.fileExists(atPath: marker.path) || Task.isCancelled { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private func log(_ message: String) {
        let report = URL.documentsDirectory.appending(path: "report.txt")
        let old = (try? String(contentsOf: report, encoding: .utf8)) ?? ""
        try? (old + message + "\n").write(to: report, atomically: true, encoding: .utf8)
    }
}
#endif
