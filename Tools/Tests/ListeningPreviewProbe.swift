#if DEBUG && targetEnvironment(simulator)
import SwiftUI

/// Runs only in the disposable simulator job. The host captures the entire
/// display before advancing to the next state.
@MainActor
struct ListeningPreviewProbe: View {
    @Environment(PlayerStore.self) private var player
    @Environment(AppSettings.self) private var settings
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
        screen = 1
        await capture("scrub")
        log("Progress before release \(player.progress)")
        screen = 2
        await capture("queue")
        screen = 3
        await capture("playlist")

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
                ListeningPreviewProbe.marks = []
                let start = Date()
                do {
                    try await player.playCollection(ids: ids, displayed: displayed, startingAt: song,
                                                    sourceID: 7, shuffled: i == 2)
                } catch { log("Playback error \(error)") }
                log("Replay \(i) playing \(player.isPlaying), local \(player.isPlayingLocalFile), start ms \(Int(Date().timeIntervalSince(start)*1000))")
                let times = Self.marks.map { name, date in
                    "\(name) \(Int(date.timeIntervalSince(start) * 1000))ms"
                }
                log("Timing \(i) " + times.joined(separator: ", "))
                try? await Task.sleep(for: .seconds(1.5))
                log("Replay \(i) progress \(player.estimatedProgress())")
            }
        }

        log("DONE")
    }

    static var marks: [(String, Date)] = []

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
