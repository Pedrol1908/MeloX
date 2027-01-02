#if DEBUG && targetEnvironment(simulator)
import AVFoundation
import MediaPlayer
import MelismaKit
import MelismaStage
import MelismaControls
import MelismaModel
import SwiftUI
import UIKit

/// Runs only in the disposable simulator job. The host captures the entire
/// display before advancing to the next state.
@MainActor
struct ListeningPreviewProbe: View {
    @Environment(PlayerStore.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(DownloadStore.self) private var downloads
    @Environment(LyricsStore.self) private var lyrics
    @State private var screen = 0
    @State private var search = SearchTabState()
    static var searchTerms: [String] = []
    static var suggestionTerms: [String] = []

    var body: some View {
        ZStack {
            switch screen {
            case 1: NowPlayingView(initialPage: .lyrics)
            case 2: NowPlayingView(initialPage: .queue)
            case 3:
                NavigationStack {
                    PlaylistDetailView(toplist: PlaylistRouteContext(MeloXDesignPreview.toplist))
                }
            case 4:
                NavigationStack {
                    SearchView(search: search)
                        .modifier(SearchTabConfiguration(search: search))
                }
            case 5...8:
                ContentView(initialTab: screen == 6 ? .librarySongs : .library)
                    .id(screen)
            case 9:
                NavigationStack { FavoritesCoverSettingsView() }
            case 10:
                ContentView(initialTab: .search)
            case 11: NowPlayingView(initialPage: .artwork)
            case 12: ContentView(initialTab: .libraryCloud)
            case 13:
                NavigationStack { PlayerAppearanceSettingsView() }
            case 14:
                NavigationStack(path: .constant([1])) {
                    Color.clear.navigationDestination(for: Int.self) { _ in
                        PlaylistDetailView(playlist: PlaylistRouteContext(Self.collectionPlaylist))
                    }
                }
            case 15:
                NavigationStack(path: .constant([1])) {
                    Color.clear.navigationDestination(for: Int.self) { _ in
                        AlbumDetailView(context: AlbumRouteContext(Self.collectionAlbum))
                    }
                }
            case 16:
                NavigationStack { LyricsAppearanceSettingsView() }
            case 17:
                NavigationStack { LyricsSettingsView() }
            case 18:
                NavigationStack { MelismaSettingsView() }
            case 19:
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                        ForEach(HomeQuickAction.allCases) { action in
                            HomeEditorialCard(action: action, isCompact: true, allowsMotion: true)
                        }
                    }
                    .padding()
                }
            default: Color.black
            }
        }
        .task { await run() }
    }

    private func run() async {
        if ProcessInfo.processInfo.environment["MELOX_LANGUAGE_UI"] == "1" {
            settings.lyricsStyle = .appleMusic
            settings.usesMelismaRenderer = true
            settings.lyricsTranslationEnabled = false
            settings.lyricsRomanizationEnabled = false
            settings.appleMusicLyricsInterfaceAutoHideDelay = 15
            await player.restore()
            await lyrics.load(for: player.currentSong)
            player.setPreviewPlaying(false)
            screen = 1
            return
        }
        if let page = ProcessInfo.processInfo.environment["MELOX_PLAYLIST_UI"] {
            await player.restore()
            library.installPreviewLibrary()
            settings.opensLibraryOverview = true
            if page == "favorites" {
                let rows = Self.longFavorites(library.favoriteSongs)
                try! library.restorePreviewFavorites(rows, ids: rows.map(\.id), artwork: nil)
                screen = 6
            } else {
                screen = 5
                try? await Task.sleep(for: .milliseconds(800))
                NotificationCenter.default.post(name: .init("MeloXPreviewNavigation"), object: "scrollPlaylist")
            }
            return
        }
        if ProcessInfo.processInfo.environment["MELOX_DRAG_UI"] == "1" {
            await presentDragFixture()
            return
        }
        settings.lyricsStyle = .appleMusic
        settings.usesMelismaRenderer = true
        settings.lyricsTapToSeek = true
        checkLyricTimeline()
        checkWordLiftPreferences()
        checkPresentationPreferences()
        await checkMelismaProcessing()
        settings.lyricsTranslationEnabled = true
        settings.appleMusicLyricsInterfaceAutoHideDelay = 15
        settings.automaticallyCachesFrequentlyPlayedSongs = true
        settings.automaticCachePlaybackThreshold = 3
        await player.restore()
        await lyrics.load(for: player.currentSong)
        if ProcessInfo.processInfo.environment["MELOX_SEEK_PREVIEW_ONLY"] == "true" {
            settings.playerVolumeControlMode = .independent
            await checkAudioSeeking()
            log("DONE")
            return
        }
        checkCollectionRendering()
        screen = 19
        await capture("home-cards")
        await capture("home-cards-motion")
        await checkLibrary()
        settings.shrinksPausedArtwork = true
        // Use independent volume for playback fixtures and exercise the system
        // volume view separately, without changing the host volume.
        settings.playerVolumeControlMode = .independent
        checkBadgePreference()
        player.setPreviewPlaying(true)
        await checkOutputRoutes()
        screen = 11
        let originalQuality = settings.quality
        let cellularQuality = settings.cellularQuality
        settings.decorativeAtmosBadge = true
        await capture("atmos-player")
        await checkSystemVolumeTrack()
        player.setPreviewPlaying(false)
        await capture("paused")
        player.setPreviewPlaying(true)
        screen = 1
        await capture("atmos-lyrics")
        checkLyricSurface(translated: true)
        await checkSeekControl(captureDrag: true)
        player.setPreviewPlaying(true)
        precondition(player.effectivePlaybackQuality == .lossless && !player.hasAtmosSource)
        precondition(settings.quality == originalQuality && settings.cellularQuality == cellularQuality)
        settings.decorativeAtmosBadge = false
        await capture("scrub")
        await checkLyricsMenu()
        await capture("original")
        checkLyricSurface(translated: false)
        let previous = lyrics.lyrics
        lyrics.setPreviewLines([
            LyricLine(time: 0, duration: 32, text: "制作人员"),
            LyricLine(time: 32, duration: 10, text: "录音：Major Yao", translation: "Recording engineer"),
            LyricLine(time: 42, duration: 10, text: "混音：Studio A"),
            LyricLine(time: 52, text: "母带：Studio B")
        ])
        settings.lyricsTranslationEnabled = true
        await capture("lyrics-mixed")
        checkLyricSurface(translated: true)
        settings.lyricsPseudoWordByWord = true
        settings.melismaWordLiftEnabled = true
        await capture("melisma-estimated")
        guard let surface = mounted(MelismaKit.LyricsView.self).first(where: { $0.automaticDisplayUpdates }) else {
            preconditionFailure("Missing active lyric view")
        }
        precondition(surface.document?.groups[1].main.hasEffectiveWordTiming == true)
        precondition(surface.configuration.meowXWordLiftHeight == 2 && !surface.configuration.effects.forcesLineTiming)
        settings.lyricsPseudoWordByWord = false
        settings.melismaWordLiftEnabled = false
        try? await Task.sleep(for: .milliseconds(500))
        precondition(surface.document?.groups[1].main.isWordTimed == false)
        log("Live pseudo timing on and off OK")
        lyrics.setPreviewLines(previous)
        await checkPresentation()
        player.setPreviewPlaying(false)
        settings.decorativeAtmosBadge = true
        screen = 13
        await capture("atmos-settings")
        settings.decorativeAtmosBadge = false
        log("Progress before release \(player.progress)")
        player.installPreviewQueue()
        let queuedIDs = player.queue.map(\.id)
        screen = 2
        await capture("queue")
        precondition(player.queue.map(\.id) == queuedIDs && player.unplayedQueueIndices == [1, 2, 3, 4, 5])
        precondition(player.queueOrigin(at: 1) == .manual && player.queueOrigin(at: 3) == .automatic)
        player.moveUpcomingQueueItems(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        var reordered = queuedIDs
        let moved = reordered.remove(at: 1)
        reordered.insert(moved, at: 3)
        precondition(player.queue.map(\.id) == reordered && player.queueOrigin(at: 3) == .manual)
        log("Up Next preserved playback order and reordered mixed sources")
        player.clearManualUpcoming()
        precondition(player.queue.count == 5 && player.queueOrigin(at: 2) == .automatic)
        player.clearPreviewPlaybackMode()
        if ProcessInfo.processInfo.environment["MELOX_LIBRARY_PREVIEW_ONLY"] == "true" {
            await checkInterruptionRecovery()
            await checkCollectionPages()
            log("DONE")
            return
        }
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

        await checkOnlinePlayback()
        await checkStallRecovery()
        await checkSuggestion()
        await checkInterruptionRecovery()
        await checkCollectionPages()
        log("DONE")
    }

    static var collectionPlaylist: Playlist {
        let sample = Song(id: 83, name: "夏日序曲", artists: [Artist(id: 900_000, name: "MeloX")],
                          album: MeloXDesignPreview.songs[0].album, durationMS: 90_000)
        let fixtures = MeloXDesignPreview.songs
        var tracks = [sample] + fixtures
        if ProcessInfo.processInfo.environment["MELOX_PLAYLIST_UI"] == "playlist" {
            tracks += (0..<80).map { index in
                let row = fixtures[index % fixtures.count]
                return Song(id: 920_000 + index, name: row.name, artists: row.artists, album: row.album)
            }
        }
        return Playlist(id: 910_001, name: "午后漫游", coverURLString: MeloXDesignPreview.covers[1],
                        trackCount: tracks.count, tracks: tracks, trackIDs: tracks.map { TrackReference(id: $0.id) })
    }

    static var collectionAlbum: Album {
        Album(id: 910_002, name: "音乐时刻", picURL: MeloXDesignPreview.covers[2],
              artists: [Artist(id: 900_000, name: "MeloX")], publishTime: 1_775_520_000_000,
              size: MeloXDesignPreview.songs.count, type: "专辑", genre: "流行",
              albumDescription: "从午后的轻快旋律到深夜的安静和声，六首歌记录一段城市里的漫步。")
    }

    private func checkCollectionPages() async {
        settings.playerBackgroundAudioResponseEnabled = false
        let songs = Self.collectionPlaylist.tracks
        await player.play(songs[0], in: songs)
        precondition(player.currentSong?.id == 83)
        screen = 14
        await capture("playlist-playing")
        Self.meterFrames = []
        try? await Task.sleep(for: .seconds(1.3))
        let frames = Self.meterFrames
        precondition(frames.count > 3, "The visible meter did not redraw")
        let ranges = (0..<5).map { column -> Float in
            let values = frames.map { $0[column] }
            return (values.max()! - values.min()!) * 11
        }
        log("Playing row spectrum \(frames.count) frames, decoder \(player.previewDecoderTime), height variation \(ranges)")
        precondition(ranges.filter { $0 > 2 }.count >= 3, "Playing columns barely moved")
        await capture("playlist-playing-b")
        let reached = await checkSeekDestination(target: 45)
        screen = 14
        if player.isPlaying { player.togglePlayback() }
        await capture("playlist-paused")
        let count = Self.meterFrames.count
        try? await Task.sleep(for: .milliseconds(260))
        precondition(Self.meterFrames.count == count, "Paused meter is still updating")
        screen = 15
        await capture("album-detail")
        precondition(reached, "The decoder failed to reach the requested time")
        await checkMP3Seeking()
    }

    private func presentDragFixture() async {
        settings.playerVolumeControlMode = .independent
        settings.automaticallyCachesFrequentlyPlayedSongs = false
        await player.restore()
        player.setVolume(0.5)
        let wav = Self.collectionPlaylist.tracks[0]
        await player.play(wav, in: [wav])
        for _ in 0..<100 {
            if player.isPlaying && player.previewDecoderTime >= 0.8 { break }
            try? await Task.sleep(for: .milliseconds(80))
        }
        precondition(player.currentSong?.id == wav.id && player.isPlaying && player.playbackIssue == nil)
        player.previewManualPause()
        library.installPreviewLibrary()
        // Mount ContentView and its mini player before requesting the real zoom presentation.
        screen = 5
        try? await Task.sleep(for: .milliseconds(800))
        precondition(!player.isPlaying && abs(player.duration - 90) < 0.5)
        NotificationCenter.default.post(name: .init("MeloXPreviewNavigation"), object: "playerDrag")
    }

    private func checkAudioSeeking() async {
        let wav = Self.collectionPlaylist.tracks[0]
        await player.play(wav, in: [wav])
        let reached = await checkSeekDestination(target: 45)
        await checkMP3Seeking()
        precondition(reached, "WAV seek regression")
    }

    private func checkMP3Seeking() async {
        let mp3 = Song(id: 84, name: "MP3 fixture", artists: [], durationMS: 6000)
        settings.usesMelismaPresentation = true
        await player.play(mp3, in: [mp3])
        let reached = await checkSeekDestination(target: 3)
        settings.usesMelismaPresentation = false
        precondition(reached, "MP3 seek regression")
    }

    private func checkSeekDestination(target: Double) async -> Bool {
        screen = 11
        try? await Task.sleep(for: .seconds(1.2))
        Self.marks.removeAll()
        let start = Date()
        let originalSong = player.currentSong?.id
        log("Before seek \(player.currentSong?.id ?? -1) position \(player.previewDecoderTime), duration \(player.duration)")
        await checkSeekControl(captureDrag: false)
        var positions = [Double]()
        for _ in 0..<40 {
            try? await Task.sleep(for: .milliseconds(100))
            let position = player.previewDecoderTime
            positions.append(position)
            if position >= target + 0.25 && player.isPlaying { break }
        }
        log("Seek events " + Self.marks.prefix(12).map { "\($0.0) at \(Int($0.1.timeIntervalSince(start) * 1000))ms" }.joined(separator: ", "))
        log("Audio deck after seek \(player.previewDecoderTime), target \(target), song \(player.currentSong?.id ?? -1), clock \(player.progress), samples \(positions)")
        guard player.currentSong?.id == originalSong, player.isPlaying, player.playbackIssue == nil,
              !Self.marks.contains(where: { $0.0.hasPrefix("deck error") || $0.0 == "load" }),
              let end = positions.last, end >= target + 0.25, end < target + 2.0 else { return false }
        return Self.marks.contains(where: { $0.0.hasPrefix("deck ready") })
    }

    static var meterFrames: [[Float]] = []

    private func mounted<T: UIView>(_ type: T.Type) -> [T] {
        func matches(_ root: UIView) -> [T] {
            if let view = root as? T { return [view] }
            return root.subviews.flatMap { matches($0) }
        }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).flatMap { matches($0) }
    }

    private func checkSeekControl(captureDrag: Bool) async {
        guard let control = mounted(PlaybackSeekControl.self).first,
              let window = control.window, let scrub = control.scrub else {
            preconditionFailure("Missing mounted seek control")
        }
        let width = control.bounds.width
        precondition(width > 180 && control.bounds.height >= 44)
        for fraction: CGFloat in [0.08, 0.5, 0.92] {
            let point = control.convert(CGPoint(x: width * fraction, y: 26), to: window)
            let hit = window.hitTest(point, with: nil)
            log("Seek hit \(fraction): \(String(describing: hit.map { type(of: $0) }))")
            precondition(hit === control, "Visible progress track is blocked")
        }
        let revision = player.seekRevision
        let startX = width * 0.12
        let initial = min(max(player.progress, 0), control.maximum)
        precondition(control.begin(at: width * 0.88))
        control.finish(at: width * 0.88 + 1)
        precondition(player.seekRevision == revision && scrub.preview == nil && !scrub.isEditing)
        precondition(control.begin(at: startX))
        precondition(scrub.position(for: player) == initial && scrub.preview == nil)
        control.move(to: startX - width - 5)
        precondition(scrub.position(for: player) == 0)
        control.move(to: startX + width + 10)
        precondition(scrub.preview == control.maximum)
        let midpoint = startX + width * CGFloat(0.5 - initial / control.maximum)
        control.move(to: midpoint)
        precondition(abs((scrub.preview ?? -1) - control.maximum / 2) < 0.001 && player.seekRevision == revision)
        log("Relative seek OK: no jump on tap, jitter, clamping and midpoint")
        if captureDrag {
            control.cancelTracking(with: nil)
            precondition(player.seekRevision == revision && !scrub.isEditing)
            guard let view = mounted(MelismaKit.LyricsView.self).first(where: {
                $0.automaticDisplayUpdates && !$0.isComposingIntoExternalSurface && $0.window != nil
            }) else { preconditionFailure("Missing standalone lyrics during seek") }
            await checkLyricDrag(view, track: control, captureDrag: true)
        } else {
            log("Preview at release \(scrub.preview ?? -1), maximum \(control.maximum)")
            control.finish(at: midpoint)
            control.finish(at: midpoint)
            log("Seek submitted \(player.progress)")
            precondition(player.seekRevision == revision + 1 && !scrub.isEditing)
        }
        log("Seek control OK: hit test, bounds, preview, cancel \(captureDrag)")
    }

    private func checkLyricDrag(_ view: MelismaKit.LyricsView, track: PlaybackSeekControl, captureDrag: Bool = false) async {
        guard let scrub = track.scrub else { preconditionFailure("Missing lyric scrub binding") }
        let mode = view.isComposingIntoExternalSurface ? "stage" : "standalone"
        let playing = player.isPlaying
        player.setPreviewPlaying(false)
        defer { player.setPreviewPlaying(playing) }
        let original = player.progress
        let revision = player.seekRevision
        let advance = settings.effectiveLyricsAdvanceTime(for: lyrics.lyrics)
        precondition(abs(original - 36) < 0.01 && track.maximum > 59 && track.bounds.width > 0)

        // Read the live renderer without synchronizing it here. A missed SwiftUI update
        // must fail even if the progress label itself already shows the correct time.
        func expectFrame(_ step: String, seconds: Double, row: Int, tolerance: Double = 0.25) async {
            let target = seconds + advance
            var observed = "no frame"
            for _ in 0..<60 {
                if let frame = view.lastFrame {
                    let timeline = frame.timeline
                    let active = frame.groups.contains { $0.index == row && $0.active }
                    observed = "time \(timeline.time), focus \(timeline.focus), highlighted \(timeline.highlighted), active \(active)"
                    if view.window != nil && view.automaticDisplayUpdates &&
                        abs(timeline.time - target) < tolerance && timeline.focus == row &&
                        timeline.highlighted.contains(row) && active {
                        log("Lyric drag \(mode) \(step): \(observed), playback \(player.progress), revision \(player.seekRevision)")
                        precondition(player.progress == original && player.seekRevision == revision && !player.isPlaying,
                                     "Lyric preview changed the paused playback position")
                        return
                    }
                }
                try? await Task.sleep(for: .milliseconds(25))
            }
            log("Lyric drag \(mode) \(step) failed: expected \(target), row \(row), got \(observed), playback \(player.progress), revision \(player.seekRevision)")
            preconditionFailure("Mounted lyrics did not follow the seek control")
        }

        // The original six-line fixture starts rows 1, 3 and 5 at 8.5, 32.5 and 56.5s.
        func x(_ seconds: Double) -> CGFloat { track.bounds.width * CGFloat(seconds / track.maximum) }
        // Melisma can preserve up to 0.35s of clock jitter on the initial pause.
        await expectFrame("before", seconds: original, row: 3, tolerance: 0.4)
        precondition(track.begin(at: x(original)))
        track.move(to: x(11))
        await expectFrame("backward", seconds: 11, row: 1)
        track.move(to: x(59))
        await expectFrame("forward", seconds: 59, row: 5)
        if captureDrag {
            await capture("dragging")
            await expectFrame("held", seconds: 59, row: 5)
        }
        precondition(scrub.isEditing)
        track.cancelTracking(with: nil)
        precondition(!scrub.isEditing && scrub.preview == nil)
        await expectFrame("cancelled", seconds: original, row: 3)
        log("Lyric drag OK: \(mode) focus 3 -> 1 -> 5 -> 3, no seek committed")
    }

    private func checkCollectionRendering() {
        typealias RGB = SIMD3<Double>
        let white = RGB(repeating: 1)
        let red = RGB(1, 0, 0)
        let blue = RGB(0, 0, 1)
        let samples: [(RGB, Bool)] = [(.zero, true), (white, false), (red, true), (RGB(1, 1, 0), false)]
        for (sample, dark) in samples {
            let p = ArtworkCollectionPalette(samples: [sample])
            precondition(p.prefersDarkAppearance == dark)
            precondition(abs(ArtworkCollectionPalette.contrast(p.primaryRGB, on: p.backgroundRGB)) >= 75)
            precondition(abs(ArtworkCollectionPalette.contrast(p.secondaryRGB, on: p.backgroundRGB)) >= 60)
            precondition(abs(ArtworkCollectionPalette.contrast(p.iconRGB, on: p.backgroundRGB)) >= 45)
        }
        let typical = ArtworkCollectionPalette(samples: [red, red, blue])
        precondition(typical.backgroundRGB.x > typical.backgroundRGB.z)
        log("Collection palette OK: APCA ink, icon contrast and dominant OKLab tone")

        let tracks: [Song] = (0..<2000).map { index in
            let album = Album(id: index, name: "test", picURL: "https://example.org/\(index).jpg")
            return Song(id: index, name: "row", artists: [], album: album)
        }
        let visible = 8...12
        for forward in [true, false] {
            let indices = forward ? [13, 14, 15, 16, 17, 18, 7, 6] : [7, 6, 5, 4, 3, 2, 13, 14]
            let urls = PlaylistTrackWindow.candidates(in: tracks, visible: visible, forward: forward, fallback: nil)
            let wanted = indices.compactMap { tracks[$0].album?.artworkURL(dimension: 160) }
            precondition(urls.count == 8 && urls == wanted)
        }
        let repeats = Array(repeating: tracks[1], count: 20)
        precondition(PlaylistTrackWindow.candidates(in: repeats, visible: visible, forward: true, fallback: nil).count == 1)
        precondition(PlaylistTrackWindow.candidates(in: [], visible: visible, forward: false, fallback: nil).isEmpty)
        let window = PlaylistTrackWindow()
        let rows = (0..<5).map { _ in PlaylistTrackIndicator() }
        for i in rows.indices { window.appear(rows[i], songID: i, position: i) }
        window.setCurrent(1)
        precondition(rows.map(\.isCurrent) == [false, true, false, false, false])
        window.setCurrent(4)
        precondition(rows.map(\.isCurrent) == [false, false, false, false, true])
        window.disappear(rows[4])
        window.setCurrent(nil)
        window.appear(rows[4], songID: 4, position: 4)
        precondition(!rows[4].isCurrent)
        log("Playlist window OK: 2000 rows, both directions, de-duplication, playback and reuse")
    }

    private func checkReadingAnchor(_ configuration: LyricsConfiguration) {
        let view = MelismaKit.LyricsView(frame: CGRect(x: 0, y: 0, width: 393, height: 620))
        view.automaticDisplayUpdates = false
        view.reduceMotionOverride = false
        var config = configuration
        config.layout.focusAnchor = .top
        config.layout.focusPosition = 0.075
        config.content.showsTranslation = false
        config.content.showsRomanization = false
        view.configuration = config
        let lines = (0..<22).map { i in
            LyricLine(time: Double(i * 10), duration: 10, text: "In the sunlight \(i)",
                      romanization: "sunlight \(i)", translation: "阳光洒落 \(i)")
        }
        let document = MelismaModel.LyricsDocument(lines: lines, duration: 220, interludes: [])
        var now = CACurrentMediaTime()
        view.install(document: document, time: 42, playing: false, hostTime: now)
        func advance(_ frames: Int) {
            for _ in 0..<frames {
                now += 1.0 / 30.0
                view.render(at: now)
            }
        }
        advance(65)
        guard let initial = view.lastFrame else { preconditionFailure("Missing initial lyric frame") }
        let focus = initial.timeline.focus
        let row = 11
        let target = initial.groups[row]
        view.scroll(by: target.y + target.height / 2 - 310, hostTime: now)
        advance(3)
        guard let baseline = view.lastFrame?.groups[row] else { preconditionFailure("No browsing frame") }
        precondition(row != focus && abs(baseline.y + baseline.height / 2 - 310) < 2)
        var maxDrift = 0.0
        var expanded = false
        for (translation, reading, frames) in [(true, false, 3), (false, false, 2), (true, true, 21), (false, false, 22)] {
            config.content.showsTranslation = translation
            config.content.showsRomanization = reading
            view.configuration = config
            for _ in 0..<frames {
                advance(1)
                guard let frame = view.lastFrame else { preconditionFailure("Missing toggled frame") }
                let current = frame.groups[row]
                expanded = expanded || current.height > baseline.height + 1
                maxDrift = max(maxDrift, abs(current.y - baseline.y))
                precondition(frame.timeline.focus == focus && current.y.isFinite)
            }
        }
        log("Reading anchor drift \(maxDrift) pt, expanded \(expanded), row \(row), focus \(focus)")
        precondition(expanded && maxDrift < 2.0)
        view.synchronize(time: 142, playing: false, seek: true, motion: .immediate, hostTime: now)
        advance(3)
        precondition(view.lastFrame?.timeline.focus == 14)
        log("Reading anchor OK: translation, pronunciation, interrupted toggles and seek")
    }

    private func checkMelismaProcessing() async {
        func lrc(_ text: String, translation: String = "") -> ResolvedLyrics {
            ResolvedLyrics(source: .netease, quality: .neteaseLineSynchronized,
                           lines: LyricParser.parse(yrc: "", lrc: text, translatedLRC: translation), isPureMusic: false)
        }

        let defaults = MelismaLyricProcessor()
        precondition(!defaults.stripCredits && !defaults.bracketVocals)
        let triple = lrc("""
        [00:10.00]桜が咲く頃に
        [00:10.00]sakura ga saku koro ni
        [00:10.00]樱花盛开的时候
        [00:14.00]君を待っている
        [00:14.00]kimi wo matte iru
        [00:14.00]我在等待着你
        [00:18.00]ずっとここで
        [00:18.00]zutto koko de
        [00:18.00]一直在这里
        """)
        let folded = await defaults.process(triple)
        precondition(folded.lines.count == 3 && folded.lines[0].duration == 4)
        precondition(folded.lines[1].id == triple.lines[3].id && folded.lines[1].translation == "我在等待着你")
        precondition(folded.lines[1].romanization == "kimi wo matte iru")
        let vocalists = lrc("[00:10]我往前走\n[00:10]你向后退\n[00:10]他在原地\n[00:14]风在吹着\n[00:14]雨在下着\n[00:14]雪在飘着")
        let unchanged = await defaults.process(vocalists)
        precondition(unchanged.lines.count == 6)
        log("MelismaFormats 1.3: CJK layers, line IDs and simultaneous voices OK")

        let credits = lrc("[00:00]录音：Major Yao\n[00:02]歌词仅供参考\n[00:05]此刻有风\n[00:09]心中的光")
        var custom = MelismaLyricProcessor(stripCredits: true)
        let raw = await defaults.process(credits)
        let cleaned = await custom.process(credits)
        precondition(raw.lines.count == 4 && cleaned.lines.map(\.text) == ["此刻有风", "心中的光"])
        let noContent = await custom.process(lrc("[00:00]录音：Major Yao"))
        let pure = await defaults.process(lrc("[00:01]纯音乐，请欣赏"))
        precondition(noContent.lines.isEmpty && !noContent.isPureMusic)
        precondition(pure.isPureMusic && pure.lines.count == 1 && pure.lines[0].time == 0)
        custom.rules = .init(keywords: "编舞", exclusions: "吉他", phrases: "暂存提示", patterns: "^demo[0-9]+$")
        let customInput = lrc("[00:00]编舞：小雨\n[00:02]吉他：小文\n[00:05]暂存提示\n[00:08]demo123\n[00:11]轻轻唱")
        let result = await custom.process(customInput)
        precondition(result.lines.map(\.text) == ["吉他：小文", "轻轻唱"])
        precondition(custom.rules.hasValidPatterns && !MelismaLyricProcessor.Rules(patterns: "[").hasValidPatterns)
        log("MelismaFormats 1.3: credits, notices, custom rules, empty and instrumental OK")

        let parts = lrc("[00:10]Paper lanterns\n[00:13](Drifting away\n[00:16]Drifting home)\n[00:19]Nobody calls",
                        translation: "[00:10]纸灯笼\n[00:13]（漂远\n[00:16]漂回家）\n[00:19]无人呼唤")
        let unmerged = await defaults.process(parts)
        let merged = await MelismaLyricProcessor(bracketVocals: true).process(parts)
        precondition(unmerged.lines.count == 4 && unmerged.lines[0].backgroundVocal == nil)
        precondition(merged.lines.count == 2 && merged.lines[1].translation == "无人呼唤")
        let backing = merged.lines[0].backgroundVocal
        precondition(backing?.text == "Drifting away Drifting home" && backing?.translation == "漂远 漂回家")
        precondition(backing?.time == 13 && backing?.duration == 6 && merged.lines[0].duration == 9)
        let rendered = MelismaModel.LyricsDocument(lines: merged.lines, duration: 30, interludes: [])
        precondition(rendered.groups[0].background?.translations.first?.text == backing?.translation)
        log("MelismaFormats 1.3: split bracket vocals with translations OK")

        let response = try! JSONDecoder().decode(LyricResponse.self, from: Data(
            #"{"yrc":{"lyric":"[1000,5000](1000,2000,0)Hold (2000,4000,0)on\n[4000,1500](4000,1500,0)Now"},"tlyric":{"lyric":17},"romalrc":[]}"#.utf8))
        precondition(response.tlyric == nil && response.romalrc == nil)
        let timed = ResolvedLyrics(source: .netease, quality: .neteaseVerbatim,
            lines: LyricParser.parse(yrc: response.yrc!.lyric!, lrc: "", translatedLRC: "broken side track"),
            isPureMusic: false)
        let fixed = await defaults.process(timed)
        precondition(fixed.lines.count == 2 && fixed.lines[0].syllables.map(\.endTime) == [2, 6])
        let invalid = await defaults.process(lrc("[00:10]听\n[00:40]风声\n[9999:00]错误时间"))
        precondition(invalid.lines.count == 2 && (invalid.lines[0].duration ?? 0) < 8)
        log("MelismaFormats 1.3: sustained tails, overlaps, missing ends and broken side tracks OK")

        let saved = settings.melismaProcessing
        settings.melismaProcessing = defaults
        await lyrics.installProcessingFixture(credits)
        precondition(lyrics.lyrics.count == 4)
        settings.melismaProcessing.stripCredits = true
        await lyrics.reprocess()
        precondition(lyrics.lyrics == cleaned.lines)
        settings.melismaProcessing = defaults
        await lyrics.reprocess()
        precondition(lyrics.lyrics == raw.lines)
        settings.melismaProcessing = saved
        log("MelismaFormats 1.3: switching without a refetch restores original lines OK")
    }

    private func checkPresentationPreferences() {
        let name = UUID().uuidString
        let scratch = UserDefaults(suiteName: name)!
        defer { scratch.removePersistentDomain(forName: name) }
        let prefs = AppSettings(defaults: scratch)
        precondition(!prefs.usesMelismaPresentation && !prefs.melismaSpringEnabled)
        precondition(prefs.melismaProcessing == MelismaLyricProcessor())
        prefs.melismaProcessing.stripCredits = true
        prefs.melismaProcessing.bracketVocals = true
        prefs.melismaProcessing.rules.keywords = "编舞"
        prefs.melismaSpringEnabled = true
        prefs.melismaSpringAmount = 0.09
        prefs.melismaSpringSpeed = 1.3
        prefs.playerBackgroundStyle = .blurredArtwork
        prefs.lyricsStyle = .eva
        prefs.appleMusicLyrics.motionPreset = .custom
        prefs.usesMelismaRenderer = false
        prefs.backgroundSelection = nil
        precondition(prefs.usesMelismaPresentation && prefs.lyricsPresentationSelection == nil)
        let restored = AppSettings(defaults: scratch)
        precondition(restored.lyricsStyle == .appleMusic && restored.backgroundSelection == nil)
        precondition(restored.isMelismaLyricsActive && restored.melismaSpringEnabled)
        precondition(restored.melismaProcessing == prefs.melismaProcessing)
        precondition(restored.melismaSpringAmount == 0.09 && restored.melismaSpringSpeed == 1.3)
        restored.melismaSpringEnabled = false
        let disabled = AppSettings(defaults: scratch)
        precondition(!disabled.melismaSpringEnabled && disabled.melismaSpringAmount == 0.09)
        precondition(disabled.melismaSpringSpeed == 1.3)
        restored.resetMelismaSpring()
        precondition(restored.usesMelismaPresentation && !restored.melismaSpringEnabled)
        precondition(restored.melismaSpringAmount == 0.06 && restored.melismaSpringSpeed == 1)
        restored.usesMelismaPresentation = false
        precondition(!restored.isMelismaLyricsActive)
        precondition(restored.lyricsStyle == .eva && restored.backgroundSelection == .blurredArtwork)
        precondition(!restored.usesMelismaRenderer && restored.lyricsPresentationSelection == .custom)
        restored.lyricsPresentationSelection = nil
        precondition(restored.backgroundSelection == nil && restored.lyricsStyle == .appleMusic)
        restored.backgroundSelection = .flowingLight
        precondition(!restored.usesMelismaPresentation && restored.lyricsStyle == .eva)
        restored.usesMelismaPresentation = true
        restored.lyricsPresentationSelection = .appleMusic26
        precondition(restored.backgroundSelection == .flowingLight && restored.lyricsStyle == .appleMusic)
        restored.usesMelismaPresentation = true
        restored.melismaSpringEnabled = true
        restored.resetPlayerSettings()
        let reset = AppSettings(defaults: scratch)
        precondition(!reset.usesMelismaPresentation && !reset.melismaSpringEnabled)
        precondition(reset.isMelismaLyricsActive && reset.usesMelismaRenderer)
        precondition(reset.melismaProcessing == MelismaLyricProcessor())
        log("Melisma custom spring default off, saved values, opt-out and independent reset OK")
        log("Melisma presentation pickers, persistence, restoration and reset OK")
    }

    // Exercise the same discovery and event binding as the mounted volume view,
    // using ordinary UISliders so no test writes to an audio output.
    private func checkSystemVolumeUpdates() {
        let host = AlignedSystemVolumeView(frame: CGRect(x: 0, y: 0, width: 269, height: 32))
        host.configureTrack()
        let source = UIView(frame: host.bounds)
        let wrapper = UIView(frame: source.bounds)
        source.addSubview(wrapper)
        func expect(_ level: Float, _ step: String) {
            log("System volume \(step): expected \(level), actual \(host.track.level), hidden \(host.track.isHidden)")
            precondition(!host.track.isHidden && abs(host.track.level - level) < 0.001, step)
        }

        host.refreshTrack(in: source, fallback: 0)
        expect(0, "muted before native slider appears")
        host.refreshTrack(in: source, fallback: 0.3)
        expect(0.3, "before native slider appears")
        let slider = UISlider(frame: wrapper.bounds.insetBy(dx: 8, dy: 4))
        slider.value = 0.3
        wrapper.addSubview(slider)
        host.refreshTrack(in: source, fallback: 0.3)
        slider.sendActions(for: .touchDown)
        slider.value = 0.715
        slider.sendActions(for: .valueChanged)
        expect(0.715, "dragging")
        slider.sendActions(for: .touchUpInside)
        host.refreshTrack(in: source, fallback: 0.3)
        expect(0.715, "stale output after release")
        slider.isHidden = true
        host.refreshTrack(in: source, fallback: 0.3)
        expect(0.715, "temporary slider loss after release")
        slider.isHidden = false
        host.refreshTrack(in: source, fallback: 0.3)
        slider.value = 0.775
        slider.sendActions(for: .valueChanged)
        expect(0.775, "second adjustment")
        host.refreshTrack(in: source, fallback: 0.715)
        expect(0.775, "late first adjustment")
        host.refreshTrack(in: source, fallback: 0.775)
        slider.value = 0.45
        host.refreshTrack(in: source, fallback: 0.45)
        expect(0.45, "external volume change")

        // Exercise the exact tracking and target/action path used by
        // MPVolumeView without touching a machine's real audio output.
        let width = host.bounds.width
        var changes = 0
        var commits = 0
        slider.addAction(UIAction { _ in changes += 1 }, for: .valueChanged)
        slider.addAction(UIAction { _ in commits += 1 }, for: .touchUpInside)
        slider.value = 0.5
        host.refreshTrack(in: source, fallback: 0.1)
        precondition(host.startDrag(at: width * 0.8))
        host.moveDrag(to: width * 0.8 + 1)
        host.finishDrag(cancelled: false)
        expect(0.5, "press and lift away from thumb")
        precondition(changes == 0 && commits == 0)
        precondition(host.startDrag(at: width * 0.8))
        host.expandTrack(1)
        host.moveDrag(to: width * 0.6)
        expect(0.3, "relative drag from 80 to 60 percent")
        host.finishDrag(cancelled: false)
        host.expandTrack(0)
        precondition(changes == 1 && commits == 1)
        precondition(host.startDrag(at: width * 0.25))
        host.moveDrag(to: width * 0.45)
        expect(0.5, "relative reverse drag")
        host.moveDrag(to: width * 1.5)
        expect(1, "maximum clamp")
        host.moveDrag(to: -width)
        expect(0, "minimum clamp")
        host.moveDrag(to: width * 0.25)
        expect(0.3, "dragging back to start")
        host.finishDrag(cancelled: true)
        precondition(commits == 1)
        host.semanticContentAttribute = .forceRightToLeft
        precondition(host.startDrag(at: width * 0.4))
        host.moveDrag(to: width * 0.25)
        host.finishDrag(cancelled: false)
        expect(0.45, "RTL drag")
        host.semanticContentAttribute = .forceLeftToRight
        precondition(host.startDrag(at: width * 0.2))
        slider.isEnabled = false
        host.refreshTrack(in: source, fallback: 0.45)
        precondition(!host.track.isHidden, "A temporarily disabled slider left a blank row")
        let replacement = UISlider(frame: slider.frame)
        replacement.value = 0.6
        wrapper.addSubview(replacement)
        host.refreshTrack(in: source, fallback: 0.6)
        host.moveDrag(to: width * 0.8)
        host.finishDrag(cancelled: false)
        expect(0.6, "route replacement cancels active drag")
        log("Relative volume OK: tap, jitter, drag, RTL, limits, cancellation and route change")
        replacement.value = 0.65
        replacement.sendActions(for: .valueChanged)
        slider.removeFromSuperview()
        slider.isEnabled = true
        slider.value = 0.1
        slider.sendActions(for: .valueChanged)
        expect(0.65, "replacement ignores old slider")
        replacement.removeFromSuperview()
        let message = UILabel(frame: wrapper.bounds)
        message.text = "Fixed volume"
        wrapper.addSubview(message)
        host.refreshTrack(in: source, fallback: 0.65)
        precondition(host.track.isHidden, "The rail overlaps the fixed-volume message")
        precondition(!host.startDrag(at: 100), "Fixed volume should not accept drags")
        message.removeFromSuperview()
        host.refreshTrack(in: source, fallback: 0.4)
        expect(0.4, "fixed-volume message removed")
        log("System volume updates OK: delayed slider, stale values, replacement and fixed output")
    }

    private func checkSystemVolumeTrack() async {
        let mode = settings.playerVolumeControlMode
        defer { settings.playerVolumeControlMode = mode }
        settings.playerVolumeControlMode = .system
        await capture("system-volume")
        guard let host = mounted(AlignedSystemVolumeView.self).first, let window = host.window else {
            preconditionFailure("Missing system volume track")
        }
        let view = host.volumeView
        log("System volume bounds \(view.bounds), unmasked \(view.layer.mask == nil)")
        precondition(view.bounds.height >= 32 && view.bounds.width > 160)
        precondition(view.frame == host.bounds && host.layer.mask == nil && view.layer.mask == nil,
                     "Fixed-volume message must keep the entire view")
        func bitmap(_ image: CGImage) -> CGContext {
            let context = CGContext(data: nil, width: image.width, height: image.height,
                                    bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                        CGBitmapInfo.byteOrder32Big.rawValue)!
            context.clear(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return context
        }
        let states: [UIControl.State] = [.normal, .highlighted, .selected, .disabled, .focused,
                                         [.selected, .highlighted]]
        for state in states {
            let images = [view.volumeThumbImage(for: state), view.minimumVolumeSliderImage(for: state),
                          view.maximumVolumeSliderImage(for: state)]
            precondition(images[0]?.size.height == 32)
            precondition(images[1]?.size.height == 7 && images[2]?.size.height == 7)
            for image in images {
                let rendered = bitmap(image!.cgImage!)
                withExtendedLifetime(rendered) {
                    let pixels = UnsafeRawBufferPointer(start: rendered.data, count: rendered.bytesPerRow * rendered.height)
                    precondition(pixels.allSatisfy { $0 == 0 }, "Native volume artwork must be clear")
                }
            }
        }
        log("System volume 7pt track and six transparent thumb states OK")
        precondition(host.track.frame == host.bounds && host.bounds.height == 32)
        func recordRail(_ name: String) {
            let frame = host.track.convert(host.track.bounds, to: window)
            log("VolumeRail \(name) \(window.bounds.width) \(window.bounds.height) \(frame.minX) \(frame.midY) \(frame.width)")
            precondition(host.track.window === window && !host.track.isHidden && host.track.alpha > 0.99,
                         "Missing mounted system volume rail in \(name)")
        }
        recordRail("system-volume")
        checkSystemVolumeUpdates()

        // Simulators often have fixed output. Render the real artwork at 2x
        // without changing system volume, including a 0% square-join regression.
        let fixture = SystemVolumeTrack(frame: CGRect(x: 0, y: 0, width: 269, height: 32))
        fixture.semanticContentAttribute = .forceLeftToRight
        fixture.contentScaleFactor = 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: fixture.bounds.size, format: format)
        for level: Float in [0, 0.5, 1] {
            fixture.level = level
            let image = renderer.image { _ in fixture.draw(fixture.bounds) }
            let pixels = bitmap(image.cgImage!)
            withExtendedLifetime(pixels) {
                let buffer = pixels.data!.assumingMemoryBound(to: UInt8.self)
                func alpha(_ x: Int, _ y: Int) -> Int { Int(buffer[y * pixels.bytesPerRow + 4 * x + 3]) }
                let mid = pixels.height / 2
                let last = pixels.width - 1
                let rows = (0..<pixels.height).filter { alpha(64, $0) > 5 }
                precondition(rows == Array((mid - 7)..<(mid + 7)), "Volume rail off speaker center")
                for x in [1, last - 1] {
                    precondition(alpha(x, mid) > 40)
                    precondition(alpha(x, mid - 7) < 5 && alpha(x, mid + 6) < 5, "Square volume end")
                }
                precondition(abs(alpha(64, mid) - (level > 0 ? 158 : 61)) <= 2)
                precondition(abs(alpha(last - 64, mid) - (level == 1 ? 158 : 61)) <= 2)
                precondition((1..<last).allSatisfy { alpha($0, mid) > 40 }, "Gap in volume rail")
            }
        }
        log("System volume pixel checks OK: centered 7pt capsule at mute, midpoint and full volume")
        // Keep the fixture offscreen. Only vary the displayed level of the mounted rail.
        let original = host.track.level
        let sample: Float = original > 0.5 ? 0.285 : 0.715
        host.track.level = sample
        await capture("volume-alignment")
        recordRail("volume-alignment")
        fixture.level = 0.45
        host.adjusting?.wrappedValue = true
        try? await Task.sleep(for: .milliseconds(650))
        precondition(abs(host.track.expansion - 1) < 0.01)
        precondition(abs(host.track.bounds.width - host.bounds.width * 1.05) < 0.5)
        precondition(abs(host.track.frame.midX - host.bounds.midX) < 0.5)
        precondition(view.frame == host.bounds, "Resizing the rail must not resize the native slider")
        fixture.frame = host.track.frame
        fixture.expansion = host.track.expansion
        let expanded = UIGraphicsImageRenderer(size: fixture.bounds.size, format: format)
            .image { _ in fixture.draw(fixture.bounds) }
        let pixels = bitmap(expanded.cgImage!)
        withExtendedLifetime(pixels) {
            let buffer = pixels.data!.assumingMemoryBound(to: UInt8.self)
            func alpha(_ x: Int, _ y: Int) -> Int { Int(buffer[y * pixels.bytesPerRow + 4 * x + 3]) }
            let mid = pixels.height / 2
            let rows = (0..<pixels.height).filter { alpha(64, $0) > 5 }
            precondition(rows == Array((mid - 17)..<(mid + 17)))
            precondition(alpha(64, mid) == 255 && abs(alpha(pixels.width - 64, mid) - 61) <= 2)
            precondition(alpha(1, mid - 16) < 5 && alpha(pixels.width - 2, mid - 16) < 5)
        }
        host.track.level = sample
        await capture("volume-pressed")
        recordRail("volume-pressed")
        host.adjusting?.wrappedValue = false
        try? await Task.sleep(for: .milliseconds(650))
        precondition(abs(host.track.expansion) < 0.01 && abs(host.track.frame.width - host.bounds.width) < 0.5)
        log("Volume press OK: centered 17pt, 105% width, round ends and unchanged touch area")
        host.track.level = original
        host.setNeedsLayout()
        host.layoutIfNeeded()
        guard host.adjustableSlider != nil else {
            log("Mounted rail visible without an adjustable system slider. Hardware hit tests unavailable")
            return
        }
        for fraction: CGFloat in [0.1, 0.5, 0.9] {
            for y in [host.bounds.minY + 0.5, host.bounds.midY, host.bounds.maxY - 0.5] {
                let point = host.convert(CGPoint(x: host.bounds.width * fraction, y: y), to: window)
                let hit = window.hitTest(point, with: nil)
                precondition(hit === host, "Physical touches must reach the relative control before the native slider")
            }
        }
        log("Mounted volume 32pt hit tests OK. Device volume changes untested")
    }

    private func checkLyricsMenu() async {
        func checkActions(_ button: LyricsMenuButton) {
            let actions = button.menu?.children.compactMap { $0 as? UIAction } ?? []
            precondition(actions.count == 2 && button.preferredMenuElementOrder == .fixed)
            let pronunciation = button.model?.romanization
            let translation = button.model?.translation
            precondition(actions[0].title == L10n.string(pronunciation == true
                ? "ui.lyrics.hide_pronunciation" : "ui.lyrics.show_pronunciation"))
            precondition(actions[1].title == L10n.string(translation == true
                ? "ui.lyrics.hide_translation" : "ui.lyrics.show_translation"))
            precondition(actions[0].attributes.contains(.disabled) == (pronunciation == nil))
            precondition(actions[1].attributes.contains(.disabled) == (translation == nil))
            precondition(actions.allSatisfy { $0.image != nil && $0.state == .off })
            precondition(actions.allSatisfy { $0.attributes.contains(.disabled) || $0.attributes.contains(.keepsMenuPresented) })
        }

        let motion = NowPlayingMotionSpec.appleMusic26.interface
        precondition(motion.languageHide.delay == 0 && motion.controlsHide.delay == 0)
        precondition(motion.languageHide.totalDuration < motion.controlsFadeOut.totalDuration)
        precondition(motion.languageShow.delay > motion.controlsShow.delay)
        precondition(NowPlayingInterfaceTransition.languageAnimation(isVisible: true, reducesMotion: true) == nil)
        func controls(_ show: Bool) {
            NotificationCenter.default.post(name: .init("PreviewLyricsControls"), object: show)
        }
        controls(true)
        try? await Task.sleep(for: .milliseconds(600))
        guard let button = mounted(LyricsMenuButton.self).first, let window = button.window else {
            preconditionFailure("Missing language menu")
        }
        let point = button.convert(CGPoint(x: 22, y: 22), to: window)
        let hit = window.hitTest(point, with: nil)
        log("Language menu hit: \(String(describing: hit.map { type(of: $0) }))")
        precondition(button.showsMenuAsPrimaryAction && button.menu != nil && hit === button)
        precondition(button.model?.translation == true && button.bounds.width >= 44)
        checkActions(button)
        func open(_ control: LyricsMenuButton) async {
            control.performPrimaryAction()
            for _ in 0..<80 where !control.presenting {
                try? await Task.sleep(for: .milliseconds(25))
            }
            log("Native language menu presented \(control.presenting)")
            precondition(control.presenting)
        }
        func choose(_ index: Int, on control: LyricsMenuButton) {
            let action = control.menu!.children[index] as! UIAction
            precondition(!action.attributes.contains(.disabled))
            control.sendAction(action)
            precondition(!control.presenting)
        }
        await open(button)
        await capture("language-menu")
        controls(false)
        try? await Task.sleep(for: .milliseconds(250))
        precondition(button.presenting && button.window != nil && settings.lyricsTranslationEnabled)
        // Dispatch the real action while the system dismissal is still running.
        // A regression that queues work until animator completion fails here.
        button.contextMenuInteraction?.dismissMenu()
        choose(1, on: button)
        precondition(!settings.lyricsTranslationEnabled)
        log("Language selection committed before animator completion")
        try? await Task.sleep(for: .milliseconds(300))
        precondition(button.model?.translation == false)
        checkActions(button)
        let before = lyrics.lyrics
        let romanization = settings.lyricsRomanizationEnabled
        settings.lyricsRomanizationEnabled = false
        lyrics.setPreviewLines([
            LyricLine(time: 0, duration: 32, text: "前奏"),
            LyricLine(time: 32, duration: 12, text: "听见风的声音", romanization: "ting jian feng de sheng yin"),
            LyricLine(time: 44, duration: 14, text: "走过海边", romanization: "zou guo hai bian")
        ])
        try? await Task.sleep(for: .milliseconds(350))
        guard let roman = mounted(LyricsMenuButton.self).first else { preconditionFailure() }
        log("Pronunciation only: \(String(describing: roman.model))")
        precondition(roman.model?.translation == nil && roman.model?.romanization == false)
        checkActions(roman)
        await open(roman)
        await capture("pronunciation-menu")
        choose(0, on: roman)
        precondition(settings.lyricsRomanizationEnabled)
        roman.contextMenuInteraction?.dismissMenu()
        await capture("language-pronunciation")
        precondition(roman.model?.romanization == true)
        checkActions(roman)
        await open(roman)
        try? await Task.sleep(for: .milliseconds(700))
        roman.contextMenuInteraction?.dismissMenu()
        try? await Task.sleep(for: .milliseconds(300))
        log("Language menu after cancel: presented \(roman.presenting)")
        precondition(!roman.presenting && settings.lyricsRomanizationEnabled)
        choose(0, on: roman)
        precondition(!settings.lyricsRomanizationEnabled)
        try? await Task.sleep(for: .milliseconds(350))
        precondition(!settings.lyricsRomanizationEnabled && roman.model?.romanization == false)
        checkActions(roman)
        let start = CACurrentMediaTime()
        controls(false)
        for _ in 0..<40 {
            try? await Task.sleep(for: .milliseconds(15))
            if mounted(LyricsMenuButton.self).isEmpty { break }
        }
        let ms = Int((CACurrentMediaTime() - start) * 1000)
        log("Language menu hide elapsed \(ms) ms, remaining \(mounted(LyricsMenuButton.self).count)")
        precondition(mounted(LyricsMenuButton.self).isEmpty, "Menu anchor remained on hidden lyrics")
        await capture("language-hidden")
        controls(true)
        lyrics.setPreviewLines(before)
        settings.lyricsRomanizationEnabled = romanization
        try? await Task.sleep(for: .milliseconds(600))
        log("Language menu order, icons, action titles, unavailable rows and motion OK")
        precondition(mounted(LyricsMenuButton.self).count == 1)
        log("Language menu selection, dismissal, hiding and restoration OK")
    }

    private func checkPresentation() async {
        settings.usesMelismaRenderer = false
        settings.lyricsPresentationSelection = nil
        await capture("melisma-lyrics")
        guard let stage = mounted(MelismaStageView.self).first,
              let viewport = stage.stageConfiguration.lyricsFrame else {
            preconditionFailure("Missing stage or lyrics viewport")
        }
        let lyricsView = stage.lyricsView
        let stageLyricsConfiguration = lyricsView.configuration
        precondition(lyricsView.meowXScaleSpring == nil && stageLyricsConfiguration.effects.inactiveRowScale == 0.98)
        log("Stage canvas \(stage.bounds), panel \(viewport), composite \(lyricsView.isComposingIntoExternalSurface), artwork \(stage.artwork != nil)")
        precondition(lyricsView.isComposingIntoExternalSurface && viewport.height > 120)
        precondition(lyricsView.document?.groups.count == lyrics.lyrics.count && lyricsView.lastFrame != nil)
        precondition(lyricsView.configuration.content.showsTranslation && lyricsView.onLineTap != nil)
        precondition(lyricsView.configuration.effects.topEdgeFadeFraction > 0)
        precondition(mounted(PlayPauseButtonView.self).count == 1 && mounted(SkipButtonView.self).count == 2)
        guard let track = mounted(PlaybackSeekControl.self).first else { preconditionFailure("Missing track") }
        precondition(viewport.maxY < track.convert(track.bounds, to: stage).minY)
        let middle = stage.convert(CGPoint(x: viewport.midX, y: viewport.midY), to: stage.window)
        let target = stage.window?.hitTest(middle, with: nil)
        log("Stage lyric hit \(String(describing: target.map { type(of: $0) }))")
        precondition(target?.isDescendant(of: lyricsView) == true || target === lyricsView)
        await checkLyricDrag(lyricsView, track: track)
        settings.melismaSpringEnabled = true
        settings.melismaWordLiftEnabled = true
        settings.melismaWordLiftHeight = 2.5
        settings.melismaWordLiftSpeed = 1.5
        settings.melismaSpringAmount = 0.08
        settings.melismaSpringSpeed = 1.2
        try? await Task.sleep(for: .milliseconds(500))
        precondition(abs(lyricsView.configuration.effects.inactiveRowScale - 0.92) < 0.001)
        precondition(abs((lyricsView.meowXScaleSpring?.stiffness ?? 0) - 547.2) < 0.001)
        let configured = lyricsView.configuration
        precondition(configured.meowXWordLiftHeight == 2.5 && configured.meowXWordLiftSpeed == 1.5)
        precondition(configured.meowXWordOffset(elapsed: -0.1, duration: 1) == 0)
        precondition(abs((configured.meowXWordOffset(elapsed: 0.7, duration: 1) ?? 0) + 2.5) < 0.001)
        let mid = configured.meowXWordOffset(elapsed: 0.3, duration: 1) ?? 0
        precondition(mid < 0 && mid > -2.5)
        settings.melismaSpringEnabled = false
        settings.melismaWordLiftEnabled = false
        try? await Task.sleep(for: .milliseconds(500))
        precondition(lyricsView.meowXScaleSpring == nil && lyricsView.configuration.effects.inactiveRowScale == 0.98)
        precondition(lyricsView.configuration.meowXWordOffset(elapsed: 0.7, duration: 1) == nil)
        log("Word lift OK: onset, rise, height, speed and restoration")
        log("Melisma live opt-in and restore to original 98 percent OK")
        screen = 11
        await capture("melisma-player")
        guard let background = mounted(MelismaStageView.self).first else { preconditionFailure() }
        precondition(background.stageConfiguration.lyricsFrame == nil && background.lyricsView.document == nil)
        precondition(!background.isUserInteractionEnabled && background.lyricsView.isComposingIntoExternalSurface)
        precondition(mounted(PlayPauseButtonView.self).first?.isPlaying == player.showsPauseButton)
        screen = 13
        await capture("melisma-background-settings")
        screen = 16
        await capture("melisma-lyrics-settings")
        screen = 17
        await capture("melisma-entry")
        screen = 18
        await capture("melisma-default")
        settings.melismaProcessing = MelismaLyricProcessor(stripCredits: true, bracketVocals: true)
        await capture("melisma-processing")
        settings.melismaProcessing = MelismaLyricProcessor()
        settings.melismaWordLiftEnabled = true
        settings.lyricsPseudoWordByWord = true
        await capture("melisma-word-lift")
        settings.resetMelismaWordLift()
        settings.lyricsPseudoWordByWord = false
        settings.melismaSpringEnabled = true
        await capture("melisma-custom")
        settings.resetMelismaSpring()
        settings.backgroundSelection = .appleMusicBackdrop
        precondition(!settings.usesMelismaPresentation && !settings.usesMelismaRenderer)
        settings.usesMelismaRenderer = true
        checkReadingAnchor(stageLyricsConfiguration)
        checkLyricSpring(stageLyricsConfiguration)
        log("Melisma controls, backdrop and stage OK")
    }

    // Use the renderer's actual per-frame output, with a deterministic clock
    // so simulation speed and the display refresh rate cannot mask a regression.
    private func checkLyricSpring(_ configuration: LyricsConfiguration) {
        let view = MelismaKit.LyricsView(frame: CGRect(x: 0, y: 0, width: 393, height: 621))
        view.automaticDisplayUpdates = false
        let name = UUID().uuidString
        let scratch = UserDefaults(suiteName: name)!
        defer { scratch.removePersistentDomain(forName: name) }
        let prefs = AppSettings(defaults: scratch)
        let start = CACurrentMediaTime()
        for pass in 0..<4 {
            let words = pass == 1
            let reduced = pass == 2
            let original = pass == 3
            view.reduceMotionOverride = reduced
            prefs.melismaSpringEnabled = !original
            var config = configuration
            MelismaLyricsSurface.configureSpring(for: view, configuration: &config, settings: prefs, reduceMotion: reduced)
            view.configuration = config
            precondition((view.meowXScaleSpring == nil) == (reduced || original))
            let lines: [LyricLine] = ["清晨", "海边", "微风", "远方"].enumerated().map { index, text in
                let t = Double(index) * 2.4
                let syllables = words ? [
                    LyricSyllable(text: String(text.prefix(1)), startTime: t, endTime: t + 1.2),
                    LyricSyllable(text: String(text.suffix(1)), startTime: t + 1.2, endTime: t + 2.4)
                ] : []
                return LyricLine(time: t, duration: 2.4, timingKind: words ? .precise : .lineSynchronized,
                                 text: text, syllables: syllables)
            }
            let document = MelismaModel.LyricsDocument(lines: lines, duration: 9.6, interludes: [])
            precondition(document.effectiveTimingMode == (words ? .word : .line))
            let host = start + Double(pass) * 12
            view.install(document: document, time: 0, playing: true, hostTime: host)
            for t in [0.2, 0.5, 1, 1.4, 1.8] { view.render(at: host + t) }

            func checkTransition(_ row: Int, at cue: Double, label: String) {
                let samples = (-12...30).map { step in
                    view.render(at: host + cue + Double(step) / 30).groups[row]
                }
                let scales = samples.map(\.scale)
                let peak = scales.max()!
                log("Lyric scale \(label): \(scales[0]) -> \(peak) -> \(scales.last!)")
                precondition(!samples[0].active && samples.last!.active)
                precondition(samples.allSatisfy { $0.y.isFinite && $0.scale.isFinite })
                if original {
                    precondition(abs(scales[0] - 0.98) < 0.003 && abs(scales.last! - 1) < 0.003)
                } else if reduced {
                    precondition(scales.allSatisfy { abs($0 - 1) < 0.0001 })
                } else {
                    precondition(abs(scales[0] - 0.94) < 0.005 && peak > 1.005 && peak < 1.04)
                    precondition(scales.suffix(6).allSatisfy { abs($0 - 1) < 0.002 })
                }
            }
            checkTransition(1, at: 2.4, label: ["line", "word", "reduced", "original"][pass])
            guard !reduced && !original else { continue }
            // A foreground clock resync snaps to the current line. Only the
            // following natural transition should spring again.
            view.synchronize(time: 3.5, playing: false, hostTime: host + 3.5)
            view.render(at: host + 3.5)
            view.synchronize(time: 3.9, playing: true, seek: true, hostTime: host + 3.9)
            precondition(abs(view.render(at: host + 3.9).groups[1].scale - 1) < 0.001)
            checkTransition(2, at: 4.8, label: words ? "word resume" : "line resume")
            view.synchronize(time: 0, playing: true, seek: true, hostTime: host + 6)
            view.render(at: host + 6)
            checkTransition(1, at: 8.4, label: words ? "word replay" : "line replay")
        }
        log("Lyric spring OK for line and word timing, resync, replay and reduced motion")
    }

    private func checkWordLiftPreferences() {
        let name = UUID().uuidString
        let scratch = UserDefaults(suiteName: name)!
        defer { scratch.removePersistentDomain(forName: name) }
        let prefs = AppSettings(defaults: scratch)
        precondition(!prefs.melismaWordLiftEnabled && !prefs.lyricsPseudoWordByWord)
        prefs.melismaWordLiftEnabled = true
        prefs.melismaWordLiftHeight = 3.5
        prefs.melismaWordLiftSpeed = 1.5
        prefs.lyricsPseudoWordByWord = true
        let restored = AppSettings(defaults: scratch)
        precondition(restored.melismaWordLiftEnabled && restored.melismaWordLiftHeight == 3.5)
        precondition(restored.melismaWordLiftSpeed == 1.5 && !restored.melismaSpringEnabled)
        restored.resetMelismaSpring()
        precondition(restored.melismaWordLiftEnabled)
        restored.melismaSpringEnabled = true
        restored.resetMelismaWordLift()
        precondition(!restored.melismaWordLiftEnabled && restored.lyricsPseudoWordByWord)
        precondition(restored.melismaSpringEnabled && restored.melismaWordLiftHeight == 2 && restored.melismaWordLiftSpeed == 1)
        restored.melismaWordLiftEnabled = true
        restored.resetPlayerSettings()
        precondition(!AppSettings(defaults: scratch).melismaWordLiftEnabled)

        let english = LyricLine(time: 0, duration: 3, timingKind: .lineSynchronized,
                                text: "You, you, it's music", translation: "翻译")
        let chinese = LyricLine(time: 3, duration: 2, timingKind: .lineSynchronized, text: "晚风，轻轻")
        let synced = LyricLine(time: 5, duration: 2, text: "晴天", syllables: [
            LyricSyllable(text: "晴", startTime: 5, endTime: 5.4),
            LyricSyllable(text: "天", startTime: 5.4, endTime: 7)
        ])
        let lines = [english, chinese, synced, LyricLine(time: 7, text: "未知尾声")]
        func make(_ estimate: Bool, _ authored: Bool) -> MelismaModel.LyricsDocument {
            MelismaModel.LyricsDocument(lines: lines, duration: 0, interludes: [],
                                        estimateMissing: estimate, showAuthored: authored)
        }
        let original = make(false, true)
        let combined = make(true, true)
        let guessed = make(true, false)
        precondition(!original.groups[0].main.isWordTimed && combined.groups[0].main.hasEffectiveWordTiming)
        precondition(combined.groups[0].main.words.map(\.text) == ["You, ", "you, ", "it's ", "music"])
        precondition(combined.groups[0].main.translations == original.groups[0].main.translations)
        precondition(combined.groups[1].main.words.count == 4 && combined.groups[1].main.text == chinese.text)
        precondition(combined.groups[1].main.words.last?.range.end == 5)
        precondition(combined.groups[2].main.words == original.groups[2].main.words)
        precondition(!combined.groups[3].main.isWordTimed && !guessed.groups[2].main.isWordTimed)
        precondition(guessed.groups[0].main.words == combined.groups[0].main.words)
        log("Fallback word timing OK: independent preferences, CJK, English, real timing and open end")
    }

    private func checkLyricTimeline() {
        let first = LyricLine(
            time: 4, duration: 2, text: "你好",
            syllables: [
                LyricSyllable(text: "你", startTime: 4, endTime: 5),
                LyricSyllable(text: "好", startTime: 5, endTime: 6)
            ],
            romanization: "ni hao", translation: "hello",
            agent: LyricAgent(identifier: "b", displayName: "B", kind: .person, alignment: .flipped),
            backgroundVocal: LyricBackgroundVocal(
                time: 5, duration: 1, text: "oh", syllables: [], translation: nil, position: .afterPrimary
            )
        )
        let last = LyricLine(time: 20, timingKind: .lineSynchronized, text: "尾声")
        let document = MelismaModel.LyricsDocument(lines: [first, last], duration: 0, interludes: [])
        precondition(document.mediaDuration == nil && document.effectiveTimingMode == .word)
        let lead = document.groups[0]
        precondition(lead.main.isDuet && lead.background?.isBackground == true)
        precondition(lead.main.words[1].range.start == 5 && lead.main.range.end == 6)
        precondition(lead.main.translations.first?.text == "hello")
        precondition(lead.main.romanizations.first?.text == "ni hao")
        precondition(document.groups[1].main.range.end == nil)
        var config = LyricsConfiguration()
        config.behavior.timing.isLeadInEnabled = false
        let cues = LyricsCueSheet(document: document, configuration: config, mediaDuration: 40)
        precondition(cues.seekTime(forGroup: 0) == 4 && cues.seekTime(forGroup: 1) == 20)
        precondition(cues.seekTime(forGroup: 2) == nil && cues.groups[1].main.range.end == 40)
        precondition(cues.interludes.contains { $0.anchor == 0 } && cues.outroRange == nil)
        log("Melisma timing OK: words, duet, backing, translation, romanization, seek, interlude, late duration")
    }

    private func checkLyricSurface(translated: Bool) {
        func findSurface(in root: UIView) -> MelismaKit.LyricsView? {
            if let view = root as? MelismaKit.LyricsView, view.automaticDisplayUpdates { return view }
            for child in root.subviews {
                if let view = findSurface(in: child) { return view }
            }
            return nil
        }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let view = windows.compactMap({ findSurface(in: $0) }).first, let frame = view.lastFrame else {
            preconditionFailure("No rendered Melisma lyrics in the player")
        }
        let config = view.configuration
        precondition(view.document?.groups.count == lyrics.lyrics.count && !frame.groups.isEmpty)
        precondition(view.onLineTap != nil && view.seekTime(forGroup: 1) == lyrics.lyrics[1].time)
        precondition(config.effects.inactiveRowScale == 0.98 && view.meowXScaleSpring == nil)
        precondition(config.content.showsTranslation == translated && config.layout.focusOffset == 0)
        precondition(!view.showsRowVisibilityMenuItems)
        precondition(view.defersSurfaceBlendToHost && config.effects.topEdgeFadeFraction == 0)
        log("Melisma frame OK: translated \(translated), focus \(frame.timeline.focus), rows \(frame.groups.count), canvas \(view.visibleCanvasRect?.height ?? view.bounds.height)/\(view.bounds.height)")
    }

    private func checkBadgePreference() {
        precondition(UIImage(named: "NowPlayingAtmosWordmark") != nil, "Missing Atmos artwork")
        let name = UUID().uuidString
        let scratch = UserDefaults(suiteName: name)!
        defer { scratch.removePersistentDomain(forName: name) }
        let preferences = AppSettings(defaults: scratch)
        precondition(!preferences.decorativeAtmosBadge)
        preferences.decorativeAtmosBadge = true
        let restored = AppSettings(defaults: scratch)
        precondition(restored.decorativeAtmosBadge)
        restored.resetPlayerSettings()
        precondition(!AppSettings(defaults: scratch).decorativeAtmosBadge)
        log("Decorative badge default, persistence and reset checked")
    }

    static var otherAudioPlaying = false

    private func checkInterruptionRecovery() async {
        let song = Song(id: 81, name: "Interruption fixture", artists: [], durationMS: 12000)
        await player.play(song, in: [song])
        for _ in 0..<50 where player.previewDecoderTime < 0.4 {
            try? await Task.sleep(for: .milliseconds(100))
        }
        let position = player.previewDecoderTime
        log("Local audio before interrupt \(position)")
        precondition(player.isPlaying && position > 0)
        Self.otherAudioPlaying = true
        player.previewInterrupt()
        player.previewInterrupt()
        player.previewInterrupt(suspended: true)
        player.previewResume(.shouldResume)
        try? await Task.sleep(for: .milliseconds(600))
        precondition(!player.isPlaying)
        Self.otherAudioPlaying = false
        for _ in 0..<40 where player.previewDecoderTime < position + 0.3 {
            try? await Task.sleep(for: .milliseconds(100))
        }
        log("Decoder after interruption \(player.previewDecoderTime)")
        precondition(player.isPlaying && player.previewDecoderTime >= position + 0.3)

        player.previewInterrupt()
        precondition(!player.isPlaying)
        player.recheckInterruptedPlayback()
        for _ in 0..<40 where !player.isPlaying {
            try? await Task.sleep(for: .milliseconds(100))
        }
        precondition(player.isPlaying)
        player.previewInterrupt()
        player.previewManualPause()
        player.previewResume(.shouldResume)
        precondition(!player.isPlaying)
        player.togglePlayback()
        try? await Task.sleep(for: .milliseconds(400))
        precondition(player.isPlaying)
        player.previewInterrupt(disconnected: true)
        player.previewResume(.shouldResume)
        try? await Task.sleep(for: .milliseconds(300))
        precondition(!player.isPlaying)
        log("Interruption recovery and cancellation OK")
    }

    static var previewOutputs: [AudioOutputPort] = [.init(.builtInSpeaker, "iPhone")]
    static var observedOutput: NowPlayingAudioOutput.Output?
    static var previewProduct: Data?
    static var previewModel: Data?

    private static func product(_ low: UInt8, vendor: UInt8 = 0x4C) -> Data {
        Data([1, vendor, 0, low, 0x20, 0, 0])
    }

    private func checkDeviceInformation() {
        typealias Device = (uid: String, name: String?)
        let devices: [Device] = [("a", "Evening"), ("b", "Evening"), ("c", "Desk"), ("d", nil)]
        func match(_ uid: String, _ name: String) -> String? {
            HeadphoneIdentity.uniqueMatch(in: devices, routeUID: uid, routeName: name,
                                          identifier: { $0.uid }, name: { $0.name })?.uid
        }
        precondition(match("A", "Renamed") == "a")
        precondition(match("other", "Evening") == nil)
        precondition(match("other", "  DESK  ") == "c")
        precondition(match("other", "") == nil && match("", "Unmatched") == nil)
        precondition(HeadphoneIdentity.modelNumber(Data(" A3063\0".utf8)) == "A3063")
        precondition(HeadphoneIdentity.modelNumber(Data([0xff])) == nil)
        precondition(HeadphoneIdentity.modelNumber(Data(repeating: 65, count: 129)) == nil)
        precondition(HeadphoneIdentity.productModel(Self.product(0x27)) == "airpodspro3")
        precondition(HeadphoneIdentity.productModel(Data([2, 0xac, 5, 0x0a, 0x20, 0, 0])) == "airpodsmax")
        precondition(HeadphoneIdentity.productModel(Self.product(0x27, vendor: 0x42)) == nil)
        precondition(HeadphoneIdentity.productModel(Self.product(0xff)) == nil)
        precondition(HeadphoneIdentity.productModel(Data([1, 0x4c, 0, 0x27])) == nil)
        precondition(AudioOutputPort.recognizedSymbol("X-A30639") == nil)
        precondition(AudioOutputPort.recognizedSymbol("AirPodsPro1,3") == AudioOutputPort.pro3Symbol)
        precondition(AudioOutputPort.recognizedSymbol("AirPods Pro 13") != AudioOutputPort.pro3Symbol)
        log("Hardware model and product ID checks OK")
    }

    private func checkOutputRoutes() async {
        precondition(settings.floatingLyrics.usesAirPlaySlot)
        checkDeviceInformation()
        let resolve = NowPlayingAudioOutput.presentation(for:)
        let pro = UIImage(systemName: "airpods.pro.gen1") != nil ? "airpods.pro.gen1" : "airpodspro"
        let pro3 = "airpods.pro.gen3"
        let nativePro3 = UIImage(systemName: pro3) != nil
        log("Pro symbols on this OS: earlier \(pro), native third generation \(nativePro3)")
        for model in ["AirPods Pro 3", "AirPods Pro (第 3 代)", "A3063", "A3064", "A3065"] {
            precondition(resolve([.init(.bluetoothA2DP, model)])?.symbol == pro3)
        }
        if nativePro3 {
            func rendered(_ symbol: String) -> Data {
                let size = CGSize(width: 80, height: 80)
                return UIGraphicsImageRenderer(size: size).pngData { _ in
                    UIImage(systemName: symbol)!.draw(in: CGRect(origin: .zero, size: size))
                }
            }
            precondition(rendered(pro3) != rendered(pro))
        }
        precondition(resolve([]) == nil)
        precondition(resolve([.init(.builtInReceiver, "iPhone"), .init(.headphones, "   ")]) == nil)
        precondition(resolve([.init(.bluetoothHFP, "Headset"), .init(.bluetoothLE, "Headset")]) ==
            NowPlayingAudioOutput.Output(name: "Headset", symbol: "headphones"))
        precondition(resolve([.init(.airPlay, "Kitchen"), .init(.airPlay, "Desk")]) ==
            NowPlayingAudioOutput.Output(name: "Kitchen · Desk", symbol: nil))
        precondition(resolve([.init(.bluetoothA2DP, "我的 AirPods Pro 2")])?.symbol == pro)
        precondition(resolve([.init(.bluetoothA2DP, "AIRPODS")])?.symbol == "airpods")
        precondition(resolve([.init(.headphones, "有线耳机")])?.symbol == "headphones")
        precondition(resolve([.init(.carAudio, "汽车")])?.symbol == "car.fill")
        precondition(resolve([.init(.airPlay, "HomePod mini")])?.symbol == "homepodmini")
        precondition(resolve([.init(.airPlay, "客厅")])?.symbol == nil)
        let scratch = UserDefaults(suiteName: UUID().uuidString)!
        let named = AudioOutputPort(.bluetoothA2DP, "Studio", uid: "pair-A", labels: ["A3063"])
        precondition(named.deviceSymbol(defaults: scratch) == pro3)
        precondition(named.cachedSymbol(defaults: scratch) == nil)
        precondition(named.recordModel("A3063", defaults: scratch) == pro3)
        let renamed = AudioOutputPort(.bluetoothA2DP, "Evening", uid: "pair-A")
        precondition(renamed.deviceSymbol(defaults: scratch) == pro3)
        let other = AudioOutputPort(.bluetoothA2DP, "Evening", uid: "pair-B")
        precondition(other.deviceSymbol(defaults: scratch) == "headphones")
        precondition(other.recordModel("A2512", defaults: scratch) == "beats.studiobuds")
        precondition(renamed.deviceSymbol(defaults: scratch) == pro3)
        let misleading = AudioOutputPort(.bluetoothA2DP, "AirPods Pro 3", uid: "pair-B")
        precondition(misleading.deviceSymbol(defaults: scratch) == "beats.studiobuds")
        precondition(misleading.recordModel("Unknown", defaults: scratch) == nil)
        precondition(other.deviceSymbol(defaults: scratch) == "beats.studiobuds")
        precondition(resolve([.init(.bluetoothA2DP, "AirPods 4")])?.symbol == "airpods.gen4")
        precondition(resolve([.init(.bluetoothA2DP, "AirPods 3")])?.symbol == "airpods.gen3")
        precondition(resolve([.init(.bluetoothA2DP, "Beats Studio Buds")])?.symbol == "beats.studiobuds")
        precondition(resolve([.init(.bluetoothA2DP, "Beats Solo 4")])?.symbol == "beats.headphones")
        precondition(resolve([.init(.bluetoothA2DP, "Powerbeats Pro 2")])?.symbol?.hasPrefix("beats.") == true)
        precondition(resolve([.init(.bluetoothA2DP, "WF-1000XM5")])?.symbol?.hasPrefix("earbuds") == true)
        precondition(resolve([.init(.airPlay, "午后听着海浪一起等晚风回来")])?.symbol == nil)
        log("Per-port rename, distinct devices, AirPods, Beats and earbuds checked")
        screen = 11
        await capture("artwork")
        precondition(Self.observedOutput == nil)

        func changeOutput(_ port: AVAudioSession.Port, _ name: String, uid: String = "",
                          product: Data? = nil, model: String? = nil) {
            Self.previewProduct = product
            Self.previewModel = model.map { Data($0.utf8) }
            Self.previewOutputs = [.init(port, name, uid: uid)]
            NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: nil)
        }
        changeOutput(.bluetoothA2DP, " AirPods Pro ")
        await capture("headphones")
        precondition(Self.observedOutput == NowPlayingAudioOutput.Output(name: "AirPods Pro", symbol: pro))
        let alias = "午后听着海浪一起等晚风回来"
        changeOutput(.bluetoothA2DP, alias, uid: "preview-pro3", product: Self.product(0x27))
        await capture("headphones-renamed")
        precondition(Self.observedOutput == NowPlayingAudioOutput.Output(name: "午后听着海浪一起等晚风回来", symbol: pro3))
        changeOutput(.bluetoothA2DP, alias, uid: "preview-beats", model: "A2512")
        await capture("headphones-beats")
        precondition(Self.observedOutput?.symbol == "beats.studiobuds")
        changeOutput(.bluetoothA2DP, "Evening", uid: "preview-pro3")
        try? await Task.sleep(for: .milliseconds(400))
        precondition(Self.observedOutput == NowPlayingAudioOutput.Output(name: "Evening", symbol: pro3))
        changeOutput(.bluetoothA2DP, "AirPods Max", uid: "preview-max", product: Self.product(0x0a))
        await capture("headphones-max")
        precondition(Self.observedOutput == NowPlayingAudioOutput.Output(name: "AirPods Max", symbol: "airpodsmax"))
        changeOutput(.bluetoothA2DP, "我的耳机", uid: "preview-unknown", product: Self.product(0xff))
        await capture("headphones-generic")
        precondition(Self.observedOutput == NowPlayingAudioOutput.Output(name: "我的耳机", symbol: "headphones"))
        let selected = Self.previewOutputs[0]
        let different = AudioOutputPort(.bluetoothA2DP, selected.name, uid: "second-headset")
        let hdmi = AudioOutputPort(.HDMI, "HDMI", uid: selected.uid)
        precondition(!selected.setPro3Fallback(true, outputs: [hdmi]))
        precondition(!selected.setPro3Fallback(true, outputs: [different]))
        precondition(!selected.setPro3Fallback(true, outputs: [selected, different]))
        precondition(selected.setPro3Fallback(true))
        precondition(resolve([selected, different])?.symbol == "headphones")
        precondition(AudioOutputPort.configurablePort(in: [selected, different]) == nil)
        try? await Task.sleep(for: .milliseconds(300))
        precondition(Self.observedOutput?.symbol == pro3 && selected.cachedSymbol() == nil)
        let savedStyle = settings.playerBackgroundStyle
        settings.playerBackgroundStyle = .blurredArtwork
        screen = 13
        await capture("headphone-icon-settings")
        settings.playerBackgroundStyle = savedStyle
        screen = 11
        changeOutput(.bluetoothA2DP, different.name, uid: different.uid)
        try? await Task.sleep(for: .milliseconds(650))
        precondition(Self.observedOutput?.symbol == "headphones")
        changeOutput(.HDMI, "HDMI", uid: selected.uid)
        try? await Task.sleep(for: .milliseconds(400))
        precondition(Self.observedOutput == NowPlayingAudioOutput.Output(name: "HDMI", symbol: "display"))
        changeOutput(.bluetoothA2DP, "改名后的耳机", uid: selected.uid)
        await capture("headphones-remembered")
        precondition(Self.observedOutput == NowPlayingAudioOutput.Output(name: "改名后的耳机", symbol: pro3))
        precondition(Self.previewOutputs[0].setPro3Fallback(false))
        try? await Task.sleep(for: .milliseconds(300))
        precondition(Self.observedOutput?.symbol == "headphones" && !selected.usesPro3Fallback())
        log("Headphone icon choice, rename, same name, route change, HDMI and reset OK")
        changeOutput(.bluetoothA2DP, "Late", uid: "preview-stale", model: "A3064")
        try? await Task.sleep(for: .milliseconds(20))
        changeOutput(.airPlay, "客厅音箱")
        try? await Task.sleep(for: .milliseconds(500))
        precondition(Self.observedOutput == NowPlayingAudioOutput.Output(name: "客厅音箱", symbol: "hifispeaker"))
        changeOutput(.builtInSpeaker, "iPhone")
        try? await Task.sleep(for: .milliseconds(500))
        precondition(Self.observedOutput == nil)
        log("Fixture output changes OK: speaker, AirPods Pro, AirPods Max, generic, AirPlay, speaker")
        screen = 0
    }

    private func checkLibrary() async {
        let expectedTabs: [AppTab] = [.home, .librarySongs, .library, .libraryCloud, .search]
        precondition(settings.visibleTabs == expectedTabs)
        let scratch = UserDefaults(suiteName: UUID().uuidString)!
        let layout = NavigationTabLayout(defaults: scratch)
        layout.setTab(.librarySongs, visible: false, in: .tabBar)
        layout.setTab(.explore, visible: true, in: .tabBar)
        let restored = NavigationTabLayout(defaults: scratch)
        precondition(restored[.tabBar].visibleItems.contains(.explore))
        precondition(!restored[.tabBar].visibleItems.contains(.librarySongs))
        restored.reset()
        precondition(restored[.tabBar].visibleItems + [.search] == expectedTabs)
        log("Default, customized and reset navigation checked")
        settings.opensLibraryOverview = true
        settings.restoresLastLibraryPage = false
        library.installPreviewLibrary()
        precondition(UIImage(named: "LibraryTab") != nil)
        screen = 5
        await capture("library")
        NotificationCenter.default.post(name: Notification.Name("MeloXPreviewPins"), object: "edit")
        await capture("pins")
        NotificationCenter.default.post(name: Notification.Name("MeloXPreviewPins"), object: "close")
        try? await Task.sleep(for: .seconds(1))
        NotificationCenter.default.post(name: Notification.Name("MeloXPreviewRecent"), object: nil)
        await capture("recent")
        await checkFavoritesNavigation()
        screen = 6
        await checkFavoritesCovers()
        settings.opensLibraryOverview = false
        settings.defaultLibraryPage = .playlists
        screen = 7
        await capture("playlists")
        settings.defaultLibraryPage = .albums
        screen = 8
        await capture("albums")
        screen = 10
        await capture("search-tab")
        screen = 12
        await capture("cloud")
        NotificationCenter.default.post(name: Notification.Name("MeloXPreviewManage"), object: nil)
        await capture("cloud-manage")
        screen = 0
    }

    private static func longFavorites(_ fixtures: [Song]) -> [Song] {
        (0..<1_942).map { i in
            let sample = fixtures[i % fixtures.count]
            return Song(id: 2_500_000_000 + i, name: sample.name, artists: sample.artists,
                        album: i % 9 == 0 ? nil : sample.album, durationMS: 190_000)
        }
    }

    private func checkFavoritesNavigation() async {
        let songs = Self.longFavorites(library.favoriteSongs)
        let ids = songs.map(\.id)
        func navigate(_ destination: String) {
            NotificationCenter.default.post(name: Notification.Name("MeloXPreviewNavigation"),
                                            object: destination)
        }
        log("Opening cached favorites via tab")
        do {
            // A pre-cover snapshot has no likedPlaylistArtworkURL.
            try library.restorePreviewFavorites(songs, ids: ids, artwork: nil)
            navigate("favorites")
            await capture("favorites-many")
            log("Replacing cached rows with a refreshed first page")
            let first = Array(songs.prefix(100))
            try library.restorePreviewFavorites(first, ids: ids, artwork: MeloXDesignPreview.toplist.artworkURL)
            try await Task.sleep(for: .milliseconds(600))
            navigate("library")
            try await Task.sleep(for: .milliseconds(600))
            log("Opening favorites from playlists")
            navigate("playlists")
            try await Task.sleep(for: .seconds(1))
            navigate("push")
            await capture("favorites-nested")
            // Cancel in-flight loads while both the tab and the pushed copy
            // of the same page have been mounted by the tab view.
            for _ in 0..<3 {
                settings.favoritesCover.style = .collage
                navigate("favorites")
                try await Task.sleep(for: .milliseconds(120))
                settings.favoritesCover.style = .latest
                try await Task.sleep(for: .milliseconds(180))
                navigate("library")
                settings.favoritesCover.style = .playlist
                try await Task.sleep(for: .milliseconds(350))
            }
            navigate("pop")
            try await Task.sleep(for: .milliseconds(400))
            library.installPreviewLibrary()
            log("Favorites navigation OK")
        } catch { fatalError("Preview navigation failed \(error)") }
    }

    private func checkFavoritesCovers() async {
        let preferences = settings.favoritesCover
        let source = FavoritesCoverSource(style: .collage, photo: nil, playlist: nil, songs: library.favoriteSongs)
        precondition(source.albums.count == 4 && Set(source.albums).count == 4)
        let partial = FavoritesCoverSource(
            style: .collage, photo: nil, playlist: nil,
            songs: [library.favoriteSongs[0], library.favoriteSongs[0], library.favoriteSongs[1]]
        )
        precondition(partial.albums.count == 2)
        let fallback = FavoritesCoverSource(style: .playlist, photo: nil, playlist: nil, songs: library.favoriteSongs)
        precondition(fallback.albums.first == source.albums.first)
        preferences.style = .playlist
        await capture("favorites")
        preferences.style = .latest
        await capture("favorites-gradient")
        preferences.style = .collage
        await capture("favorites-collage")
        guard let data = UIImage(named: "MeloXLogo")?.pngData() else { fatalError("Missing photo fixture") }
        do {
            try await preferences.setPhoto(data)
            let restored = FavoritesCoverPreferences(defaults: .standard)
            precondition(restored.style == .photo && restored.photoURL != nil)
            precondition(restored.photoURL == preferences.photoURL)
            let url = restored.photoURL!
            let photo = FavoritesCoverSource(style: .photo, photo: url, playlist: nil, songs: [])
            let decoded = await photo.image()
            precondition(decoded?.cgImage != nil, "Saved cover could not be decoded")
            await capture("favorites-photo")
            do {
                try await preferences.setPhoto(Data([1, 2, 3]))
                fatalError("Accepted invalid photo")
            } catch {
                precondition(preferences.photoURL == url)
            }
            try preferences.removePhoto()
            precondition(preferences.style == .playlist && !FileManager.default.fileExists(atPath: url.path))
            log("Favorite covers checked, photo saved, restored and removed")
        } catch { fatalError("Photo fixture failed \(error)") }
        preferences.style = .collage
        screen = 9
        await capture("cover-settings")
    }

    private func checkOnlinePlayback() async {
        let items = [1111, 1112].map { Song(id: $0, name: "Stream \($0)", artists: [], durationMS: 6000) }
        Self.marks = []
        let start = Date()
        await player.play(items[0], in: items)
        log("Online first \(player.currentSong?.id == 1111 && player.isPlaying && !player.isPlayingLocalFile), start ms \(Int(Date().timeIntervalSince(start)*1000))")
        try? await Task.sleep(for: .milliseconds(800))
        log("Online progress \(player.estimatedProgress())")
        for _ in 0..<240 {
            if player.currentSong?.id == 1112 && player.isPlaying { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        log("Auto advance \(player.currentSong?.id == 1112 && player.isPlaying && !player.isPlayingLocalFile)")
        logTiming(start)
        try? await Task.sleep(for: .milliseconds(800))
        log("Next progress \(player.estimatedProgress())")
        if player.isPlaying { player.togglePlayback() }
    }

    private func checkStallRecovery() async {
        let item = Song(id: 1113, name: "Stalled stream", artists: [], durationMS: 6000)
        Self.marks = []
        let start = Date()
        await player.play(item, in: [item])
        for _ in 0..<80 {
            if player.currentSong?.id == item.id && player.isPlaying { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        let recovered = player.currentSong?.id == item.id && player.isPlaying && !player.isPlayingLocalFile
        log("Stalled stream recovered \(recovered), start ms \(Int(Date().timeIntervalSince(start)*1000))")
        logTiming(start)
        try? await Task.sleep(for: .milliseconds(800))
        log("Recovery progress \(player.estimatedProgress())")
        if player.isPlaying { player.togglePlayback() }
    }

    private func checkSuggestion() async {
        settings.searchSuggestionsEnabled = true
        search.query = "午后"
        screen = 4
        try? await Task.sleep(for: .milliseconds(500))
        search.isPresented = true
        for _ in 0..<100 where search.suggestions.isEmpty {
            try? await Task.sleep(for: .milliseconds(100))
        }
        await capture("suggestions")
        log("Searches before selection \(Self.searchTerms.count)")
        guard let first = search.suggestions.first else {
            log("No suggestion")
            return
        }
        search.submit(first)
        await capture("results")
        log("First suggestion \(first), retained \(search.query == first), hidden \(search.suggestions.isEmpty)")
        log("Suggestions \(Self.suggestionTerms.joined(separator: ","))")
        log("Searches \(Self.searchTerms.joined(separator: ","))")
    }

    static var marks: [(String, Date)] = []

    private func logTiming(_ start: Date) {
        let times = Self.marks.map { name, date in
            "\(name) \(Int(date.timeIntervalSince(start) * 1000))ms"
        }
        log("Stages " + times.joined(separator: ", "))
        log("Track \(player.currentSong?.id ?? 0), loading \(player.isLoading), playing \(player.isPlaying), error \(player.playbackIssue != nil)")
    }

    private func capture(_ name: String) async {
        try? await Task.sleep(for: .seconds(2.2))
        log("Capture \(name)")
        await Self.waitForCapture(name)
    }

    static func waitForCapture(_ name: String) async {
        let marker = URL.documentsDirectory.appending(path: name + ".done")
        // A busy simulator host can take more than 30s for a screenshot.
        for _ in 0..<2400 {
            if FileManager.default.fileExists(atPath: marker.path) || Task.isCancelled { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
        fatalError("Host did not acknowledge screenshot \(name)")
    }

    private func log(_ message: String) {
        let report = URL.documentsDirectory.appending(path: "report.txt")
        let old = (try? String(contentsOf: report, encoding: .utf8)) ?? ""
        try? (old + message + "\n").write(to: report, atomically: true, encoding: .utf8)
    }
}
#endif
