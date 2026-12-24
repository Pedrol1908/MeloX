import Foundation
import Observation
import OSLog

private enum LyricsLiveActivityPublication: Equatable {
    case inactive
    case content(LyricsLiveActivityPublicationSignature)
}

private struct LyricsLiveActivityPublicationSignature: Equatable {
    let songID: Int
    let currentLyricID: LyricLine.ID?
    let nextLyricID: LyricLine.ID?
    let isPlaying: Bool
    let title: String
    let subtitle: String
    let compactText: String
    let compactScrollDistancePoints: Int
    let artworkURL: URL?
    let preferences: LyricsLiveActivityPreferences
    let durationMilliseconds: Int
}

private struct ListenTogetherSavedPlaybackOptions {
    let repeatMode: RepeatMode
    let wasShuffled: Bool
    let autoplayEnabled: Bool
    let autoMixEnabled: Bool
}

@MainActor
@Observable
final class PlayerStore {
    private static let beatAnalysisLogger = Logger(
        subsystem:
            Bundle.main.bundleIdentifier
                ?? "MeloX",
        category: "BeatNet"
    )

    private(set) var currentSong: Song?
    private(set) var isPlaying = false
    private(set) var progress: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var seekRevision = 0
    private(set) var isLoading = false
    private(set) var playbackIssue: PlaybackIssue?
    private(set) var volume: Double = 1
    private(set) var isListenTogetherSessionActive = false
    private(set) var isHeartModeActive = false
    private var roamingSession: UUID?
    @ObservationIgnored private var roamingPage: Task<Void, Error>?
    var isPrivateRoaming: Bool { roamingSession != nil }

    private(set) var repeatMode: RepeatMode = .off
    private(set) var isAutoplayEnabled = false
    private(set) var isAutoMixEnabled = false
    private(set) var autoMixTransitionProgress: Double?
    private(set) var autoMixTransitionKind:
        AutoMixTransitionKind?
    private(set) var autoMixIncomingSongName: String?
    private(set) var queueModeIndicator:
        QueuePlaybackModeIndicator?
    private(set) var currentBeatTimeline:
        PlaybackBeatTimeline?
    private(set) var beatAnalysisStatus:
        PlaybackBeatAnalysisStatus = .idle
    private(set) var effectivePlaybackQuality: MusicQuality?
    private(set) var sleepTimer: PlaybackSleepTimer

    var currentAudioSpectrum: PlaybackAudioSpectrumSnapshot {
        engine.audioSpectrumSnapshot
    }

    @ObservationIgnored private var audioSpectrumObserverCount = 0

    func beginAudioSpectrumObservation() {
        audioSpectrumObserverCount += 1
        if audioSpectrumObserverCount == 1 {
            engine.setAudioSpectrumAnalysisEnabled(true)
        }
    }

    func endAudioSpectrumObservation() {
        guard audioSpectrumObserverCount > 0 else { return }
        audioSpectrumObserverCount -= 1
        if audioSpectrumObserverCount == 0 {
            engine.setAudioSpectrumAnalysisEnabled(false)
        }
    }

    var availablePlaybackQualities: [MusicQuality] {
        guard currentSong != nil else { return [] }
        guard !isResolvingCurrentSongAudioAvailability else { return [] }
        if currentSongAudioAvailability.isKnown {
            return MusicQuality.allCases.filter { quality in
                currentSongAudioAvailability.supports(
                    apiLevel: quality.apiLevel
                ) == true || quality == effectivePlaybackQuality
            }
        }
        return effectivePlaybackQuality.map { [$0] } ?? []
    }

    private var playbackQueue = PlaybackQueue()
    private let shuffle = PlaybackShuffle()
    @ObservationIgnored private var collectionRequest: UUID?
    @ObservationIgnored private var collectionTask: Task<Void, Never>?

    var queue: [Song] { playbackQueue.songs }
    var currentIndex: Int { playbackQueue.currentIndex }
    var isShuffled: Bool { playbackQueue.isShuffled }
    var unplayedQueueIndices: [Int] {
        playbackQueue.upcomingIndices(wraps: false)
    }
    var upcomingQueueIndices: [Int] {
        playbackQueue.upcomingIndices(
            wraps: repeatMode == .all
        )
    }
    var queueModeBadgeSystemImage: String? {
        queueModeIndicator?.systemImage
    }
    @ObservationIgnored
    var onListenTogetherTransport: ((ListenTogetherCommandType, Int?) -> Void)?

    @ObservationIgnored
    var onListenTogetherQueueEdit: (() -> Void)?

    var listenTogetherDisplaySongIDs: [Int] {
        queue.map(\.id)
    }
    /// Room playlist reports stay in display order. Shuffle only chooses the
    /// next track on this device; publishing the permutation makes the server
    /// echo a reordered queue back to both sides.
    var listenTogetherRandomSongIDs: [Int] {
        listenTogetherDisplaySongIDs
    }
    /// True while this device is resolving the next listen-together track and
    /// intends to play it. `isPlaying` is still false during that gap.
    var isPreparingListenTogetherAutoplay: Bool {
        isListenTogetherSessionActive
            && currentLoadShouldAutoplay
            && (isLoading || isResolvingSource)
    }
    var listenTogetherReportedPlaying: Bool {
        isPlaying || isPreparingListenTogetherAutoplay
    }
    var isAutoMixTransitioning: Bool {
        autoMixTransitionProgress != nil
    }
    var canPlayNext: Bool {
        isPrivateRoaming || isAutoplayEnabled
            || (
                queue.count > 1
                    && playbackQueue.canMove(
                        by: 1,
                        wraps: repeatMode == .all
                    )
            )
    }

    @ObservationIgnored
    private let api: NeteaseAPI

    private var currentSongAudioAvailability:
        SongAudioAvailability = .unknown

    private var isResolvingCurrentSongAudioAvailability = false

    @ObservationIgnored
    private var detailedPlaybackSongs: [Song.ID: Song] = [:]

    @ObservationIgnored
    private var audioAvailabilityTask: Task<Void, Never>?

    @ObservationIgnored
    private let settings: AppSettings

    @ObservationIgnored
    private let downloads: DownloadStore

    @ObservationIgnored
    private let engine: AudioPlaybackEngine

    @ObservationIgnored
    private let beatAnalyzer: AutoMixAudioAnalyzer

    @ObservationIgnored
    private let autoMixCoordinator:
        AutoMixPlaybackCoordinator

    @ObservationIgnored
    private let nowPlayingSession: NowPlayingSession

    @ObservationIgnored
    private let lyricsLiveActivityController:
        LyricsLiveActivityController

    @ObservationIgnored
    private let lyricsNotificationController:
        LyricsNotificationController

    @ObservationIgnored
    private let persistence: PlaybackPersistence

    @ObservationIgnored
    private let historyRecorder: PlaybackHistoryRecorder

    @ObservationIgnored
    private var loadGeneration = 0

    @ObservationIgnored
    private var beatAnalysisGeneration = 0

    @ObservationIgnored
    private var beatAnalysisTask:
        Task<Void, Never>?

    @ObservationIgnored
    private var isResolvingSource = false

    @ObservationIgnored
    private var hasRestoredPlayback = false

    @ObservationIgnored
    private var interruption = PlaybackInterruption()

    @ObservationIgnored
    private var interruptionCheck: Task<Void, Never>?

    @ObservationIgnored
    private var lastPersistedSecond = -1

    @ObservationIgnored
    private var playbackTimelineClock = PlaybackTimelineClock()

    @ObservationIgnored
    private var historySourceID: Int?

    @ObservationIgnored
    private var hasRecordedCurrentStart = false

    @ObservationIgnored
    private var isUsingDownloadedSource = false

    private var currentLoadShouldAutoplay = false

    /// Keep the transport interactive even before the engine has a playable item.
    var showsPauseButton: Bool { isLoading ? currentLoadShouldAutoplay : isPlaying }

    /// Engine failures retried for this song before the unavailable alert.
    private var playbackRecoveryAttempts = 0

    private var currentPlaybackSource: PlaybackSource?

    /// Describes the source, independent of route capabilities and output processing.
    var hasAtmosSource: Bool {
        PlaybackFormatLabel.isAtmos(currentPlaybackSource?.format)
    }

    @ObservationIgnored private var nextPreparation: Task<Void, Never>?
    @ObservationIgnored private var prefetchedSongID: Int?
    private struct PreparedStream {
        let id: Int
        let quality: MusicQuality
        let cookie: String
        let source: PlaybackSource
        let created = ContinuousClock.now
    }
    @ObservationIgnored private var preparedStream: PreparedStream?

    @ObservationIgnored
    private var isLoadingAutoplayRecommendations = false

    @ObservationIgnored
    private var nowPlayingLyricsSongID: Int?

    @ObservationIgnored
    private var nowPlayingLyrics: [LyricLine] = []

    @ObservationIgnored
    private var publishedNowPlayingLyricID: LyricLine.ID?

    @ObservationIgnored
    private var publishedLyricsLiveActivity:
        LyricsLiveActivityPublication?

    @ObservationIgnored
    private var listenTogetherSavedPlaybackOptions:
        ListenTogetherSavedPlaybackOptions?

    /// Set when the user changes shuffle or repeat after the room session
    /// starts, so the initial server snapshot cannot overwrite that choice.
    private var listenTogetherPlayModeTouched = false

    init(
        api: NeteaseAPI,
        settings: AppSettings,
        library: LibraryStore,
        downloads: DownloadStore,
        lyricsNotificationController:
            LyricsNotificationController,
        persistence: PlaybackPersistence? = nil,
        onPlaybackRecorded: @escaping (Song) -> Void = { _ in }
    ) {
        self.api = api
        self.settings = settings
        self.downloads = downloads
        self.persistence = persistence ?? PlaybackPersistence()
        historyRecorder = PlaybackHistoryRecorder(
            api: api,
            settings: settings,
            onRecorded: onPlaybackRecorded
        )
        let engine = AudioPlaybackEngine(
            equalizerConfiguration: settings.equalizer.configuration
        )
        self.engine = engine
        let beatAnalyzer = AutoMixAudioAnalyzer()
        self.beatAnalyzer = beatAnalyzer
        autoMixCoordinator = AutoMixPlaybackCoordinator(
            api: api,
            downloads: downloads,
            engine: engine,
            analyzer: beatAnalyzer
        )
        nowPlayingSession = NowPlayingSession(settings: settings, api: api, library: library)
        lyricsLiveActivityController = LyricsLiveActivityController()
        self.lyricsNotificationController =
            lyricsNotificationController
        sleepTimer = PlaybackSleepTimer()
        bindEngine()
        bindAutoMixCoordinator()
        bindRemoteCommands()
        AudioPlaybackSessionConfigurator.preferredMixMode =
            settings.alwaysMixesWithOtherApps
            ? .mixWithOthers
            : .exclusive
        applyVolumeControlMode()
        sleepTimer.setExpirationHandler { [weak self] in
            guard let self else { return }
            self.setLocalPlaybackIntent(false)
            self.persistSnapshot()
        }
    }

    func restore() async {
        guard !hasRestoredPlayback else { return }
        hasRestoredPlayback = true
        #if DEBUG && targetEnvironment(simulator)
        if MeloXDesignPreview.isEnabled {
            playbackQueue.replace(with: MeloXDesignPreview.songs, startingAt: 0)
            currentSong = playbackQueue.currentSong
            duration = 214
            progress = 36
            reanchorPlaybackTimeline(to: progress, rate: 0)
            return
        }
        #endif
        guard let snapshot = persistence.load(), !snapshot.queue.isEmpty else {
            lyricsLiveActivityController.synchronize(with: nil)
            lyricsNotificationController.clear()
            return
        }

        playbackQueue.restore(
            songs: snapshot.queue,
            currentIndex: snapshot.currentIndex,
            isShuffled: snapshot.isShuffled,
            shuffledOrder: snapshot.shuffledOrder,
            origins: snapshot.origins
        )
        currentSong = playbackQueue.currentSong
        duration = TimeInterval(currentSong?.durationMS ?? 0) / 1_000
        progress = clampedPlaybackPosition(snapshot.progress)
        reanchorPlaybackTimeline(to: progress, rate: 0)
        repeatMode = RepeatMode(rawValue: snapshot.repeatMode) ?? .off
        volume = min(max(snapshot.volume, 0), 1)
        historySourceID = snapshot.historySourceID
        roamingSession = snapshot.privateRoamingEnabled == true && !settings.cookie.isEmpty ? UUID() : nil
        isHeartModeActive = snapshot.heartModeEnabled ?? false
        isAutoplayEnabled = snapshot.autoplayEnabled ?? false
        isAutoMixEnabled = snapshot.autoMixEnabled ?? false
        updateQueueModeIndicator(
            preferred: snapshot.queueModeIndicator.flatMap(
                QueuePlaybackModeIndicator.init(rawValue:)
            )
        )
        applyVolumeControlMode()

        await loadCurrentSong(
            autoplay: false,
            startAt: progress
        )
    }

    func beginListenTogetherSession() {
        guard listenTogetherSavedPlaybackOptions == nil else { return }
        listenTogetherSavedPlaybackOptions =
            ListenTogetherSavedPlaybackOptions(
                repeatMode: repeatMode,
                wasShuffled: isShuffled,
                autoplayEnabled: isAutoplayEnabled,
                autoMixEnabled: isAutoMixEnabled
            )
        isListenTogetherSessionActive = true
        listenTogetherPlayModeTouched = false
        repeatMode = .all
        if isShuffled {
            playbackQueue.setShuffleOrder(nil)
        }
        isAutoplayEnabled = false
        isAutoMixEnabled = false
        endPrivateRoaming()
        isHeartModeActive = false
        cancelAutoMixPreparation()
        updateQueueModeIndicator()
        persistSnapshot()
    }

    func endListenTogetherSession() {
        guard let saved = listenTogetherSavedPlaybackOptions else {
            return
        }
        listenTogetherSavedPlaybackOptions = nil
        isListenTogetherSessionActive = false
        listenTogetherPlayModeTouched = false
        repeatMode = saved.repeatMode
        if isShuffled != saved.wasShuffled { toggleShuffle() }
        isAutoplayEnabled = saved.autoplayEnabled
        isAutoMixEnabled = saved.autoMixEnabled
        updateQueueModeIndicator()
        persistSnapshot()
        prepareAutoMixIfNeeded()
    }

    func synchronizeListenTogetherPlayback(
        songs: [Song],
        targetSongID: Int,
        progress targetProgress: TimeInterval,
        isPlaying shouldPlay: Bool,
        adoptsRoomPlayMode: Bool,
        playMode: String?
    ) async {
        guard !songs.isEmpty,
              let targetIndex = songs.firstIndex(where: {
                  $0.id == targetSongID
              }) else {
            return
        }

        endPrivateRoaming()
        isHeartModeActive = false
        if adoptsRoomPlayMode, !listenTogetherPlayModeTouched {
            applyListenTogetherPlayMode(playMode)
        }
        let queueChanged = songs.map(\.id) != queue.map(\.id)
        let songChanged = currentSong?.id != targetSongID

        if songChanged {
            recordCurrentPlayback()
        }
        if queueChanged || currentIndex != targetIndex {
            adoptListenTogetherQueue(
                songs: songs,
                targetIndex: targetIndex
            )
        }

        cancelInterruptionRecovery()
        if !songChanged, isResolvingSource {
            currentLoadShouldAutoplay = shouldPlay
            let clamped = clampedPlaybackPosition(targetProgress)
            progress = clamped
            reanchorPlaybackTimeline(to: clamped, rate: 0)
            updateNowPlayingState()
            persistSnapshot()
            return
        }

        if songChanged || !engine.hasCurrentItem {
            hasRecordedCurrentStart = false
            await loadCurrentSong(
                autoplay: shouldPlay,
                startAt: max(targetProgress, 0)
            )
            return
        }

        currentSong = songs[targetIndex]
        nowPlayingSession.setSong(
            songs[targetIndex],
            duration: duration,
            queueIndex: currentIndex,
            queueCount: queue.count,
            lyricsDisplaySettings:
                nowPlayingLyricsDisplaySettings
        )

        if abs(estimatedProgress() - targetProgress) > 0.35 {
            seek(to: targetProgress, reportsToRoom: false)
        }

        currentLoadShouldAutoplay = shouldPlay
        if shouldPlay {
            playbackIssue = nil
            engine.play()
        } else {
            engine.pause()
        }
        updateNowPlayingState()
        persistSnapshot()
    }

    func synchronizeListenTogetherQueue(songs: [Song]) {
        guard let currentSong,
              let index = songs.firstIndex(where: { $0.id == currentSong.id }),
              songs.map(\.id) != queue.map(\.id) else { return }
        adoptListenTogetherQueue(songs: songs, targetIndex: index)
        nowPlayingSession.setSong(
            currentSong,
            duration: duration,
            queueIndex: currentIndex,
            queueCount: queue.count,
            lyricsDisplaySettings: nowPlayingLyricsDisplaySettings
        )
        updateNowPlayingState()
        persistSnapshot()
    }

    private func adoptListenTogetherQueue(
        songs: [Song],
        targetIndex: Int
    ) {
        let queueChanged = songs.map(\.id) != queue.map(\.id)
        if queueChanged {
            cancelAutoMixPreparation()
            playbackQueue.replace(
                with: songs,
                startingAt: targetIndex
            )
            historySourceID = nil
        } else if currentIndex != targetIndex {
            _ = playbackQueue.select(index: targetIndex)
        }
    }

    private func applyListenTogetherPlayMode(_ playMode: String?) {
        guard isListenTogetherSessionActive,
              let mode = playMode?.uppercased() else {
            return
        }
        if mode.contains("SINGLE") {
            repeatMode = .one
        } else if mode.contains("LOOP") {
            repeatMode = .all
        } else {
            repeatMode = .off
        }
        updateQueueModeIndicator()
    }

    func play(
        _ song: Song,
        in songs: [Song]? = nil,
        sourceID: Int? = nil,
        startAt: TimeInterval = 0
    ) async {
        let formerQueueIDs = listenTogetherDisplaySongIDs
        recordCurrentPlayback()
        if songs != nil || !queue.contains(where: { $0.id == song.id }) { endPrivateRoaming() }
        isHeartModeActive = false
        if let songs, !songs.isEmpty {
            let index = songs.firstIndex(where: { $0.id == song.id }) ?? 0
            let order = isShuffled ? shuffle.order(for: songs.map(\.id), keeping: index) : nil
            playbackQueue.replace(with: songs, startingAt: index, shuffleOrder: order)
            historySourceID = sourceID
        } else if let existingIndex = queue.firstIndex(where: { $0.id == song.id }) {
            _ = playbackQueue.select(index: existingIndex)
        } else {
            playbackQueue.replace(with: [song], startingAt: 0, shuffleOrder: isShuffled ? [0] : nil)
            historySourceID = sourceID
        }
        hasRecordedCurrentStart = false
        let maximumPosition = TimeInterval(song.durationMS) / 1_000
        let playbackPosition = maximumPosition > 0
            ? max(0, min(startAt, maximumPosition))
            : max(0, startAt)
        await loadCurrentSong(
            autoplay: true,
            startAt: playbackPosition,
            reportsToRoom: true,
            queueChanged: formerQueueIDs != listenTogetherDisplaySongIDs
        )
    }

    func playAll(_ songs: [Song], sourceID: Int? = nil, shuffled: Bool = false) async {
        await replaceQueueAndPlay(
            songs,
            sourceID: sourceID,
            shuffled: shuffled || isShuffled,
            activatesHeartMode: false
        )
    }

    /// Start the selected track from the visible page/local downloads. A
    /// large collection must never gate local playback on fetching every page.
    func playCollection(
        ids: [Int], displayed: [Song], startingAt song: Song?,
        sourceID: Int?, shuffled: Bool
    ) async throws {
        let request = UUID()
        collectionRequest = request
        let generation = loadGeneration
        let cookie = settings.cookie
        var collection = PagedPlayback(
            ids: ids, displayed: displayed, downloaded: downloads.downloadedSongs,
            selected: song, shuffle: (shuffled || isShuffled) ? shuffle : nil,
            offline: api.isOffline
        )
        // A random first track may be outside the visible page. Fetch its
        // metadata alone, falling back to known tracks if the request fails.
        if let id = collection.missingStartID {
            do {
                collection.add(try await api.songDetails(ids: [id]))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard collection.page() != nil else { throw error }
            }
        }
        try Task.checkCancellation()
        guard request == collectionRequest, generation == loadGeneration,
              settings.cookie == cookie, let page = collection.page() else { return }

        collectionTask?.cancel()
        recordCurrentPlayback()
        let changed = page.songs.map(\.id) != listenTogetherDisplaySongIDs
        playbackQueue.replace(with: page.songs, startingAt: page.index, shuffleOrder: page.order)
        updateQueueModeIndicator(preferred: .shuffle)
        historySourceID = sourceID
        endPrivateRoaming()
        isHeartModeActive = false
        hasRecordedCurrentStart = false
        let revision = playbackQueue.revision
        await loadCurrentSong(autoplay: true, reportsToRoom: true, queueChanged: changed)

        guard request == collectionRequest, revision == playbackQueue.revision,
              settings.cookie == cookie, !api.isOffline,
              page.songs.count < collection.ids.count else { return }
        collectionTask = Task(priority: .utility) { @MainActor [weak self] in
            await self?.completeCollection(collection, page: page, cookie: cookie, revision: revision)
        }
    }

    private func completeCollection(
        _ initial: PagedPlayback, page: PagedPlayback.Page, cookie: String, revision: Int
    ) async {
        var collection = initial
        var page = page
        var revision = revision
        let missing = collection.missingIDs
        for offset in stride(from: 0, to: missing.count, by: 100) {
            guard revision == playbackQueue.revision, cookie == settings.cookie,
                  !Task.isCancelled else { return }
            let ids = Array(missing.dropFirst(offset).prefix(100))
            let details: [Song]
            do {
                details = try await api.songDetails(ids: ids)
            } catch {
                // Keep the playable queue even when a later page is unavailable.
                return
            }
            guard revision == playbackQueue.revision, cookie == settings.cookie,
                  !Task.isCancelled, !isAutoMixTransitioning else { return }
            collection.add(details)
            // Publish the next page promptly and coalesce the rest to avoid
            // rebuilding a large queue for every network callback.
            guard offset == 0 || offset + 100 >= missing.count else { continue }
            let order = page.order ?? []
            let played = order.prefix((order.firstIndex(of: currentIndex) ?? -1) + 1)
            guard let updated = collection.page(
                current: page.positions[currentIndex],
                played: played.map { page.positions[$0] }
            ), updated.songs.count > page.songs.count else { continue }
            playbackQueue.replace(with: updated.songs, startingAt: updated.index, shuffleOrder: updated.order)
            revision = playbackQueue.revision
            page = updated
            nowPlayingSession.updateQueue(index: currentIndex, count: queue.count)
            persistSnapshot()
            onListenTogetherQueueEdit?()
            prepareAutoMixIfNeeded()
        }
    }

    func startPrivateRoaming(with songs: [Song]) async {
        await replaceQueueAndPlay(songs, sourceID: nil, activatesHeartMode: false, privateRoaming: true)
    }

    private func endPrivateRoaming() {
        roamingPage?.cancel()
        roamingPage = nil
        roamingSession = nil
    }

    func loadRoamingPage() async throws {
        guard let session = roamingSession else { return }
        if let roamingPage { return try await roamingPage.value }
        let cookie = settings.cookie
        let task = Task { @MainActor in
            defer { if roamingSession == session { roamingPage = nil } }
            // The radio endpoint serves small batches and can repeat the previous batch.
            for _ in 0..<3 {
                let batch = try await api.personalFM()
                try Task.checkCancellation()
                guard roamingSession == session, cookie == settings.cookie else { throw CancellationError() }
                var known = Set(queue.map(\.id))
                let newSongs = batch.filter { known.insert($0.id).inserted }
                if !newSongs.isEmpty {
                    playbackQueue.append(contentsOf: newSongs)
                    persistSnapshot()
                    return
                }
            }
            throw APIError.server(statusCode: 200, message: L10n.string("ui.home.error.no_playable_recommendations"))
        }
        roamingPage = task
        try await task.value
    }

    func playHeartMode(
        playlistID: Int,
        seedSongID: Int
    ) async throws {
        let songs = try await api.intelligenceModeSongs(
            seedSongID: seedSongID,
            playlistID: playlistID
        )
        try Task.checkCancellation()
        await replaceQueueAndPlay(
            songs,
            sourceID: playlistID,
            activatesHeartMode: true
        )
    }

    func disableHeartMode() {
        guard isHeartModeActive else { return }
        isHeartModeActive = false
        persistSnapshot()
    }

    private func replaceQueueAndPlay(
        _ songs: [Song],
        sourceID: Int?,
        shuffled: Bool = false,
        activatesHeartMode: Bool,
        privateRoaming: Bool = false
    ) async {
        guard !songs.isEmpty else { return }
        let order = shuffled ? shuffle.order(for: songs.map(\.id)) : nil
        recordCurrentPlayback()
        let queueChanged = songs.map(\.id) != listenTogetherDisplaySongIDs
        playbackQueue.replace(with: songs, startingAt: order?.first ?? 0, shuffleOrder: order)
        updateQueueModeIndicator(preferred: .shuffle)
        historySourceID = sourceID
        endPrivateRoaming()
        if privateRoaming { roamingSession = UUID() }
        isHeartModeActive = activatesHeartMode
        hasRecordedCurrentStart = false
        await loadCurrentSong(autoplay: true, reportsToRoom: true, queueChanged: queueChanged)
    }

    func togglePlayback() {
        guard currentSong != nil else { return }
        if isLoading || engine.hasCurrentItem {
            setLocalPlaybackIntent(!showsPauseButton)
        } else {
            Task { @MainActor [weak self] in
                await self?.retry()
            }
        }
    }

    private func setLocalPlaybackIntent(_ shouldPlay: Bool) {
        cancelInterruptionRecovery()
        currentLoadShouldAutoplay = shouldPlay
        if shouldPlay {
            playbackIssue = nil
            engine.play()
        } else {
            engine.pause()
            persistSnapshot()
        }
        updateNowPlayingState()
        onListenTogetherTransport?(shouldPlay ? .play : .pause, currentSong?.id)
    }

    func retry() async {
        guard currentSong != nil else { return }
        await loadCurrentSong(
            autoplay: true,
            startAt: estimatedProgress(),
            reportsToRoom: true
        )
    }

    func dismissPlaybackIssue() {
        playbackIssue = nil
    }

    func selectPlaybackQuality(_ quality: MusicQuality, forCellularData: Bool? = nil) {
        let targetsCellularData = forCellularData ?? api.isCellularData
        let currentQuality = targetsCellularData
            ? settings.cellularQuality
            : settings.quality
        guard currentQuality != quality else { return }
        let shouldAutoplay = isPlaying
            || (isLoading && currentLoadShouldAutoplay)
        let resumePosition = engine.currentPlaybackTime
            ?? estimatedProgress()
        let songID = currentSong?.id
        if targetsCellularData {
            settings.cellularQuality = quality
        } else {
            settings.quality = quality
        }
        guard targetsCellularData == api.isCellularData, let songID else { return }
        seekRevision += 1
        let qualityChangeRevision = seekRevision
        Task { @MainActor [weak self] in
            guard let self,
                  self.currentSong?.id == songID else { return }
            let startPosition =
                self.seekRevision == qualityChangeRevision
                ? resumePosition
                : self.estimatedProgress()
            await self.loadCurrentSong(
                autoplay: shouldAutoplay,
                startAt: startPosition
            )
        }
    }

    func next() async {
        await moveToNext(recordingCurrentPlayback: true)
    }

    private func moveToNext(recordingCurrentPlayback: Bool) async {
        guard !queue.isEmpty else { return }
        if isPrivateRoaming, unplayedQueueIndices.isEmpty {
            let session = roamingSession
            let index = currentIndex
            do { try await loadRoamingPage() }
            catch is CancellationError { return }
            catch {
                if session == roamingSession, let song = currentSong {
                    playbackIssue = PlaybackIssue(song: song, error: error)
                }
                return
            }
            guard session == roamingSession, index == currentIndex else { return }
        } else if !playbackQueue.canMove(
            by: 1,
            wraps: repeatMode == .all
        ), isAutoplayEnabled {
            let generation = loadGeneration
            await appendAutoplayRecommendationsIfNeeded()
            guard generation == loadGeneration else { return }
        }
        if recordingCurrentPlayback {
            recordCurrentPlayback()
        }
        guard playbackQueue.canMove(
            by: 1,
            wraps: repeatMode == .all
        ) else {
            stopAtQueueEnd()
            return
        }
        guard playbackQueue.move(by: 1, wraps: repeatMode == .all) else {
            stopAtQueueEnd()
            return
        }
        hasRecordedCurrentStart = false
        await loadCurrentSong(autoplay: true, reportsToRoom: true)
    }

    func previous() async {
        guard !queue.isEmpty else { return }
        if settings.previousRestartsCurrentSong, progress > 5 {
            seek(to: 0)
            return
        }
        guard playbackQueue.canMove(by: -1, wraps: repeatMode == .all) else {
            seek(to: 0)
            return
        }
        recordCurrentPlayback()
        guard playbackQueue.move(by: -1, wraps: repeatMode == .all) else { return }
        hasRecordedCurrentStart = false
        await loadCurrentSong(autoplay: true, reportsToRoom: true)
    }

    func playFromQueue(at index: Int) async {
        guard queue.indices.contains(index) else { return }
        recordCurrentPlayback()
        guard playbackQueue.select(index: index) else { return }
        hasRecordedCurrentStart = false
        await loadCurrentSong(autoplay: true, reportsToRoom: true)
    }

    func queueOrigin(at index: Int) -> QueueOrigin {
        guard playbackQueue.origins.indices.contains(index) else { return .collection }
        let origin = playbackQueue.origins[index]
        if origin == .collection && (isPrivateRoaming || isHeartModeActive) { return .automatic }
        return origin
    }

    func clearManualUpcoming() {
        cancelAutoMixPreparation()
        playbackQueue.clearManualUpcoming()
        nowPlayingSession.updateQueue(index: currentIndex, count: queue.count)
        onListenTogetherQueueEdit?()
        persistSnapshot()
        prepareAutoMixIfNeeded()
    }

    func addToPlaybackQueue(_ song: Song) {
        cancelAutoMixPreparation()
        playbackQueue.enqueueManual(song)
        nowPlayingSession.updateQueue(index: currentIndex, count: queue.count)
        onListenTogetherQueueEdit?()
        persistSnapshot()
        prepareAutoMixIfNeeded()
    }

    func playNext(_ song: Song) async {
        guard currentSong != nil, !queue.isEmpty else {
            await play(song)
            return
        }

        cancelAutoMixPreparation()
        playbackQueue.insertNext(song)
        nowPlayingSession.updateQueue(index: currentIndex, count: queue.count)
        onListenTogetherQueueEdit?()
        persistSnapshot()
        prepareAutoMixIfNeeded()
    }

    func moveUpcomingQueueItems(
        fromOffsets source: IndexSet,
        toOffset destination: Int
    ) {
        cancelAutoMixPreparation()
        let previousIDs = listenTogetherDisplaySongIDs
        playbackQueue.moveUpcomingSongs(
            fromOffsets: source,
            toOffset: destination,
            wraps: repeatMode == .all
        )
        if listenTogetherDisplaySongIDs != previousIDs {
            onListenTogetherQueueEdit?()
        }
        persistSnapshot()
        prepareAutoMixIfNeeded()
    }

    func seek(to seconds: TimeInterval, reportsToRoom: Bool = true) {
        let clamped = clampedPlaybackPosition(seconds)
        cancelAutoMixPreparation()
        progress = clamped
        reanchorPlaybackTimeline(to: clamped, rate: 0)
        seekRevision += 1
        engine.seek(to: clamped)
        if reportsToRoom {
            onListenTogetherTransport?(.progress, currentSong?.id)
        }
        updateNowPlayingState(
            forceNowPlayingLyrics: true,
            forceLyricsLiveActivity: true
        )
        persistSnapshot()
    }

    func setNowPlayingLyrics(_ lyrics: [LyricLine], for songID: Int?) {
        guard let songID, currentSong?.id == songID else { return }
        nowPlayingLyricsSongID = songID
        nowPlayingLyrics = lyrics
        updateNowPlayingLyricMetadata()
        updateLyricsLiveActivity()
        updateLyricsNotification()
    }

    func applySystemNowPlayingLyricsPreference() {
        updateNowPlayingLyricMetadata(force: true)
    }

    func applyLockScreenArtworkPreference() {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            nowPlayingSession.applyLockScreenArtworkPreference()
        }
        #endif
    }

    func applyLyricsLiveActivityPreference() {
        updateLyricsLiveActivity(force: true)
    }

    func applyLyricsNotificationPreference() {
        updateLyricsNotification(force: true)
    }

    func refreshLyricsNotification() {
        updateLyricsNotification()
    }

    func presentLyricsNotificationPreview() {
        let song = currentSong
        let lyrics = currentSongLyrics
        lyricsNotificationController.presentPreview(
            song: song,
            lyrics: lyrics,
            playbackTime:
                estimatedProgress()
                    + settings.effectiveLyricsAdvanceTime(
                        for: lyrics
                    )
        )
    }

    func refreshLyricsLiveActivity() {
        updateLyricsLiveActivity(force: true)
    }

    func estimatedProgress(at date: Date = Date()) -> TimeInterval {
        playbackTimelineClock.position(
            at: date,
            duration: playbackDurationLimit
        )
    }

    private var playbackDurationLimit: TimeInterval {
        if duration.isFinite, duration > 0 {
            return duration
        }
        return TimeInterval(currentSong?.durationMS ?? 0) / 1_000
    }

    private func clampedPlaybackPosition(
        _ position: TimeInterval
    ) -> TimeInterval {
        let normalized = position.isFinite
            ? max(position, 0)
            : 0
        let maximum = playbackDurationLimit
        guard maximum.isFinite, maximum > 0 else {
            return normalized
        }
        return min(normalized, maximum)
    }

    private func reanchorPlaybackTimeline(
        to position: TimeInterval,
        rate: Double,
        at date: Date = Date()
    ) {
        playbackTimelineClock.reanchor(
            to: position,
            rate: rate,
            at: date
        )
    }

    func beatDebugSnapshot(
        at date: Date = Date()
    ) -> PlaybackBeatDebugSnapshot? {
        currentBeatTimeline?.debugSnapshot(
            at: estimatedProgress(at: date)
        )
    }

    func clearCurrentSongBeatAnalysis() {
        resetBeatAnalysis()
    }

    func clearPlaybackAnalysisCache() async {
        cancelAutoMixPreparation()
        resetBeatAnalysis()
        await beatAnalyzer.clearCache()
        scheduleBeatAnalysisIfNeeded()
        prepareAutoMixIfNeeded()
    }

    @discardableResult
    func analyzeCurrentSongBeats() async -> PlaybackBeatTimeline? {
        guard let song = currentSong,
              !song.isPodcastProgram,
              let source = currentPlaybackSource else {
            currentBeatTimeline = nil
            beatAnalysisStatus = .idle
            return nil
        }
        if let currentBeatTimeline {
            return currentBeatTimeline
        }
        if case .analyzing = beatAnalysisStatus {
            return nil
        }

        beatAnalysisGeneration += 1
        let generation = beatAnalysisGeneration
        let songID = song.id
        beatAnalysisStatus = .analyzing
        let request = AutoMixAnalysisRequest(
            songID: songID,
            source: source,
            duration: max(
                duration,
                TimeInterval(song.durationMS) / 1_000
            ),
            isDownloaded: isUsingDownloadedSource
        )

        do {
            let analysis = try await beatAnalyzer.analyzeFullTrack(
                request
            )
            try Task.checkCancellation()
            guard generation == beatAnalysisGeneration,
                  currentSong?.id == songID,
                  currentPlaybackSource == source else {
                return nil
            }
            guard let timeline = PlaybackBeatTimeline(
                analysis: analysis
            ) else {
                throw AutoMixAnalysisError
                    .invalidModelOutput
            }
            currentBeatTimeline = timeline
            beatAnalysisStatus = .ready(
                bpm: timeline.bpm,
                confidence: timeline.confidence
            )
            return timeline
        } catch is CancellationError {
            guard generation == beatAnalysisGeneration else {
                return nil
            }
            restoreBeatAnalysisStatus()
            return nil
        } catch {
            guard generation == beatAnalysisGeneration,
                  currentSong?.id == songID,
                  currentPlaybackSource == source else {
                return nil
            }
            beatAnalysisStatus = .failed(
                message: error.localizedDescription
            )
            Self.beatAnalysisLogger.error(
                "Beat analysis failed for song \(songID, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
            return nil
        }
    }

    private func resetBeatAnalysis() {
        beatAnalysisTask?.cancel()
        beatAnalysisTask = nil
        beatAnalysisGeneration += 1
        currentBeatTimeline = nil
        beatAnalysisStatus = .idle
    }

    private func scheduleBeatAnalysisIfNeeded() {
        guard settings.playerBackgroundStyle
            == .flowingLight,
            settings
                .playerBackgroundBeatEffectsEnabled,
            currentSong?.isPodcastProgram == false,
            currentPlaybackSource != nil,
            currentBeatTimeline == nil else {
            return
        }
        if case .analyzing = beatAnalysisStatus {
            return
        }

        beatAnalysisTask?.cancel()
        beatAnalysisTask = Task {
            [weak self] in
            await self?.analyzeCurrentSongBeats()
        }
    }

    private func restoreBeatAnalysisStatus() {
        if let currentBeatTimeline {
            beatAnalysisStatus = .ready(
                bpm: currentBeatTimeline.bpm,
                confidence:
                    currentBeatTimeline.confidence
            )
        } else {
            beatAnalysisStatus = .idle
        }
    }

    func setVolume(_ value: Double) {
        volume = min(max(value, 0), 1)
        applyVolumeControlMode()
        persistSnapshot()
    }

    func applyVolumeControlMode() {
        let effectiveVolume = settings.playerVolumeControlMode == .independent
            ? volume
            : 1
        engine.setVolume(effectiveVolume)
    }

    func applyEqualizerSettings() {
        engine.setEqualizerConfiguration(settings.equalizer.configuration)
    }

    func cycleRepeatMode() {
        if isListenTogetherSessionActive {
            listenTogetherPlayModeTouched = true
        }
        cancelAutoMixPreparation()
        switch repeatMode {
        case .off:
            repeatMode = .all
            queueModeIndicator = .repeatAll
        case .all:
            repeatMode = .one
            queueModeIndicator = .repeatOne
        case .one:
            repeatMode = .off
            updateQueueModeIndicator()
        }
        persistSnapshot()
    }

    func toggleShuffle() {
        if isListenTogetherSessionActive {
            listenTogetherPlayModeTouched = true
        }
        applyShuffleOrder(isShuffled ? nil : shuffle.order(for: queue.map(\.id), keeping: currentIndex))
    }

    private func applyShuffleOrder(_ order: [Int]?) {
        cancelAutoMixPreparation()
        playbackQueue.setShuffleOrder(order)
        updateQueueModeIndicator(preferred: .shuffle)
        persistSnapshot()
        prepareAutoMixIfNeeded()
    }

    func toggleAutoplay() {
        guard !isListenTogetherSessionActive else { return }
        isAutoplayEnabled.toggle()
        if isAutoplayEnabled {
            queueModeIndicator = .autoplay
        } else {
            updateQueueModeIndicator()
        }
        persistSnapshot()
        guard isAutoplayEnabled else { return }

        Task { @MainActor [weak self] in
            await self?.appendAutoplayRecommendationsIfNeeded()
        }
    }

    func toggleAutoMix() {
        guard !isListenTogetherSessionActive else { return }
        setAutoMixEnabled(!isAutoMixEnabled)
    }

    func setAutoMixEnabled(_ isEnabled: Bool) {
        guard !isListenTogetherSessionActive else { return }
        guard isAutoMixEnabled != isEnabled else { return }
        isAutoMixEnabled = isEnabled
        if isEnabled {
            queueModeIndicator = .autoMix
        } else {
            updateQueueModeIndicator()
            cancelAutoMixPreparation()
        }
        persistSnapshot()
        if isEnabled {
            prepareAutoMixIfNeeded()
        }
    }

    func resetAutoMixPreference() {
        if let saved = listenTogetherSavedPlaybackOptions {
            listenTogetherSavedPlaybackOptions =
                ListenTogetherSavedPlaybackOptions(
                    repeatMode: saved.repeatMode,
                    wasShuffled: saved.wasShuffled,
                    autoplayEnabled: saved.autoplayEnabled,
                    autoMixEnabled: false
                )
            isAutoMixEnabled = false
            cancelAutoMixPreparation()
            persistSnapshot()
            return
        }

        setAutoMixEnabled(false)
    }

    func applyAutoMixSettings() {
        cancelAutoMixPreparation()
        persistSnapshot()
        guard isAutoMixEnabled else { return }
        prepareAutoMixIfNeeded()
    }

    private func loadCurrentSong(
        autoplay: Bool,
        startAt: TimeInterval = 0,
        reportsToRoom: Bool = false,
        queueChanged: Bool = false
    ) async {
        guard let song = playbackQueue.currentSong else { return }
        cancelInterruptionRecovery()
        let formerSongID = currentSong?.id
        if song.id != formerSongID {
            playbackRecoveryAttempts = 0
        }
        cancelAutoMixPreparation()
        loadGeneration += 1
        let generation = loadGeneration
        // Publish play intent before unload and before `currentSong` changes.
        // Listen-together observes both, and the new item is not playing yet.
        currentLoadShouldAutoplay = autoplay
        isResolvingSource = true
        isLoading = true
        // Unloading can publish the outgoing deck's final clock sample.
        // Finish those callbacks before initializing the incoming song's timeline.
        engine.unload()
        currentSong = song
        let cachedDetailedSong = detailedPlaybackSongs[song.id]
        resolveCurrentSongAudioAvailability(
            for: song,
            generation: generation
        )
        resetBeatAnalysis()
        duration = TimeInterval(song.durationMS) / 1_000
        let playbackStartPosition = clampedPlaybackPosition(startAt)
        progress = playbackStartPosition
        reanchorPlaybackTimeline(
            to: playbackStartPosition,
            rate: 0
        )
        isPlaying = false
        isUsingDownloadedSource = false
        currentPlaybackSource = nil
        effectivePlaybackQuality = nil
        playbackIssue = nil
        if nowPlayingLyricsSongID != song.id {
            nowPlayingLyricsSongID = nil
            nowPlayingLyrics = []
            publishedNowPlayingLyricID = nil
        }
        nowPlayingSession.setSong(
            song,
            duration: duration,
            queueIndex: currentIndex,
            queueCount: queue.count,
            lyricsDisplaySettings: nowPlayingLyricsDisplaySettings
        )
        updateNowPlayingState()
        persistSnapshot()
        if reportsToRoom {
            onListenTogetherTransport?(.goTo, formerSongID)
        }
        if queueChanged {
            onListenTogetherQueueEdit?()
        }

        do {
            let source: PlaybackSource
            if let ref = song.musicSource {
                source = try await MusicSourceLibrary.shared.resolve(ref)
            } else if LocalMusicLibrary.identifiers.contains(song.id) {
                source = try await LocalMusicLibrary.shared.source(for: song.id)
            } else {
                source = try await playbackSourceRetryingTransientFailure(
                    for: song,
                    cachedDetailedSong: cachedDetailedSong,
                    generation: generation
                )
            }
            guard generation == loadGeneration, currentSong?.id == song.id else { return }
            isResolvingSource = false
            currentPlaybackSource = source
            effectivePlaybackQuality = source.quality
            // Loading the decoder activates the audio session even for paused
            // items. Keep the resolved source until the interruption clears.
            if interruption.pending {
                isLoading = false
                updateNowPlayingState()
                return
            }
            let shouldAutoplay = currentLoadShouldAutoplay
            let resolvedStartPosition = estimatedProgress()
            await engine.load(
                source,
                startAt: resolvedStartPosition,
                autoplay: shouldAutoplay
            )
        } catch is CancellationError {
            return
        } catch {
            guard generation == loadGeneration, currentSong?.id == song.id else { return }
            cancelInterruptionRecovery()
            isResolvingSource = false
            isLoading = false
            isPlaying = false
            playbackIssue = PlaybackIssue(song: song, error: error)
            updateNowPlayingState()
            persistSnapshot()
        }
    }

    /// `/api/song/enhance/player/url/v1` sometimes returns HTTP 200 with a null
    /// URL on the first try. The app treats that as a copyright/region error.
    /// Retry only this song, before showing the alert or starting audio.
    private func playbackSourceRetryingTransientFailure(
        for song: Song,
        cachedDetailedSong: Song?,
        generation: Int
    ) async throws -> PlaybackSource {
        // Consume at most once. A retry must get a fresh address, and we
        // never wait for unfinished lookups or prefer them over local audio.
        let prepared = preparedStream
        preparedStream = nil
        let attempts = 3
        var lastError: Error?
        for attempt in 0..<attempts {
            if attempt > 0 {
                try await Task.sleep(for: .milliseconds(400 * attempt))
            }
            guard generation == loadGeneration, currentSong?.id == song.id else {
                throw CancellationError()
            }
            do {
                if let downloadedSource = downloads.localPlaybackSource(songID: song.id) {
                    isUsingDownloadedSource = true
                    return downloadedSource
                }
                isUsingDownloadedSource = false
                if attempt == 0, let prepared, prepared.id == song.id,
                   prepared.quality == api.playbackQuality,
                   prepared.cookie == settings.cookie,
                   prepared.created.duration(to: ContinuousClock.now) < .seconds(30) {
                    return prepared.source
                }
                // A playlist or search result can already include quality
                // availability. Skip requests for known unavailable variants.
                return try await api.playbackSource(for: cachedDetailedSong ?? song)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                guard Self.isRetryablePlaybackSourceError(error) else {
                    throw error
                }
            }
        }
        throw lastError ?? APIError.noPlayableSource
    }

    private static func isRetryablePlaybackSourceError(_ error: Error) -> Bool {
        if let apiError = error as? APIError {
            switch apiError {
            case .noPlayableSource, .emptyResponse, .invalidResponse:
                return true
            case .server(let statusCode, _) where statusCode >= 500:
                return true
            case .server, .requestEncoding, .notLoggedIn:
                return false
            }
        }
        return error is URLError
    }

    private func handlePlaybackEnded() async {
        cancelInterruptionRecovery()
        recordCurrentPlayback(completed: true)
        if repeatMode == .one {
            hasRecordedCurrentStart = false
            seek(to: 0)
            engine.play()
            return
        }
        await moveToNext(recordingCurrentPlayback: false)
    }

    private func handleEngineFailure(_ error: Error) async {
        if isResolvingSource {
            return
        }
        if interruption.pending, currentPlaybackSource != nil {
            // A session interruption can stop the decoder. Do not discard a
            // valid download or open another stream while audio is unavailable.
            engine.unload()
            return
        }
        if let playbackError = error as? AudioPlaybackError,
           case .itemFailed = playbackError,
           isUsingDownloadedSource,
           let song = currentSong {
            let resumePosition = estimatedProgress()
            let shouldAutoplay = currentLoadShouldAutoplay
            isUsingDownloadedSource = false
            downloads.discardInvalidDownload(songID: song.id)
            await loadCurrentSong(
                autoplay: shouldAutoplay,
                startAt: resumePosition
            )
            return
        }

        if let playbackError = error as? AudioPlaybackError,
           case .itemFailed = playbackError,
           playbackRecoveryAttempts < 2,
           currentSong != nil {
            playbackRecoveryAttempts += 1
            let resumePosition = estimatedProgress()
            let shouldAutoplay = currentLoadShouldAutoplay
            await loadCurrentSong(
                autoplay: shouldAutoplay,
                startAt: resumePosition
            )
            return
        }

        if let song = currentSong {
            playbackIssue = PlaybackIssue(song: song, error: error)
        }
        isLoading = false
        isPlaying = false
        updateNowPlayingState()

        #if os(iOS)
        if #available(iOS 26.0, *) {
            nowPlayingSession.stopAnimatedArtwork()
        }
        #endif

        if let playbackError = error as? AudioPlaybackError,
           case .itemFailed = playbackError {
            engine.unload()
        }
        persistSnapshot()
    }

    private func stopAtQueueEnd() {
        cancelInterruptionRecovery()
        cancelAutoMixPreparation()
        engine.pause()
        engine.seek(to: 0)
        progress = 0
        reanchorPlaybackTimeline(to: 0, rate: 0)
        seekRevision += 1
        isPlaying = false
        isLoading = false
        currentLoadShouldAutoplay = false
        onListenTogetherTransport?(.pause, currentSong?.id)
        updateNowPlayingState()
        #if os(iOS)
        if #available(iOS 26.0, *) {
            nowPlayingSession.stopAnimatedArtwork()
        }
        #endif
        persistSnapshot()
    }

    private func bindEngine() {
        settings.airPlayLyricsLatency = engine.airPlayOutputLatency
        engine.onOutputRouteChanged = { [weak self] in
            guard let self else { return }
            self.settings.airPlayLyricsLatency = self.engine.airPlayOutputLatency
        }
        engine.onStateChanged = { [weak self] state in
            guard let self else { return }
            switch state {
            case .idle:
                self.isPlaying = false
                if !self.isResolvingSource {
                    self.isLoading = false
                }
            case .loading:
                self.isPlaying = false
                self.isLoading = true
            case .paused:
                self.isPlaying = false
                if self.engine.expectsPlaybackToContinue {
                    self.isLoading = true
                    self.currentLoadShouldAutoplay = true
                } else {
                    self.isLoading = false
                }
            case .playing:
                self.isPlaying = true
                self.isLoading = false
                self.currentLoadShouldAutoplay = true
                self.playbackRecoveryAttempts = 0
                self.playbackIssue = nil
                self.recordCurrentPlaybackStartIfNeeded()
                self.scheduleBeatAnalysisIfNeeded()
                self.prepareAutoMixIfNeeded()
            }
            self.updateNowPlayingState()
        }
        engine.onPlaybackClockChanged = { [weak self] sample in
            self?.handlePlaybackClockSample(sample)
        }
        engine.onDurationChanged = { [weak self] value in
            guard let self else { return }
            self.duration = value
            self.updateNowPlayingState()
        }
        engine.onPlaybackEnded = { [weak self] in
            guard let generation = self?.loadGeneration else { return }
            Task { @MainActor in
                guard let self, self.loadGeneration == generation else { return }
                await self.handlePlaybackEnded()
            }
        }
        engine.onFailure = { [weak self] error in
            guard let generation = self?.loadGeneration else { return }
            Task { @MainActor in
                guard let self, self.loadGeneration == generation else { return }
                await self.handleEngineFailure(error)
            }
        }
        engine.onInterruptionBegan = { [weak self] event in
            self?.handleAudioInterruptionBegan(event)
        }
        engine.onResumptionSignal = { [weak self] signal in
            self?.checkInterruptionRecovery(signal)
        }
        engine.onOutputDeviceDisconnected = { [weak self] in
            self?.cancelInterruptionRecovery()
            self?.currentLoadShouldAutoplay = false
        }
    }

    func applyBackgroundAudioMixPolicy() {
        AudioPlaybackSessionConfigurator.preferredMixMode =
            settings.alwaysMixesWithOtherApps
            ? .mixWithOthers
            : .exclusive
        let shouldContinue =
            isPlaying || engine.expectsPlaybackToContinue
        if engine.hasCurrentItem, shouldContinue {
            engine.resumeInPlace()
        }
        updateNowPlayingState()
    }

    private func handleAudioInterruptionBegan(
        _ event: AudioSessionInterruptionBegan
    ) {
        if AudioPlaybackSessionConfigurator.isApplyingConfiguration,
           !event.routeDisconnected, !event.wasSuspended {
            return
        }
        if event.wasSuspended && !event.routeDisconnected {
            // This delayed notice can arrive after the user already restarted playback.
            checkInterruptionRecovery(.check)
            return
        }
        let wantsPlayback = isPlaying || engine.expectsPlaybackToContinue
            || (isResolvingSource && currentLoadShouldAutoplay)
        interruption.begin(
            wantsPlayback: wantsPlayback && currentSong != nil && playbackIssue == nil,
            disconnected: event.routeDisconnected
        )
        currentLoadShouldAutoplay = false
        engine.pause()
        if !isResolvingSource { isLoading = false }
        updateNowPlayingState()
        checkInterruptionRecovery(.check)
    }

    func recheckInterruptedPlayback() {
        checkInterruptionRecovery(.foreground)
    }

    private func cancelInterruptionRecovery() {
        interruptionCheck?.cancel()
        interruptionCheck = nil
        interruption.cancel()
    }

    private func checkInterruptionRecovery(_ signal: PlaybackInterruption.Signal) {
        interruptionCheck?.cancel()
        interruptionCheck = nil
        guard interruption.pending else { return }
        if attemptInterruptionRecovery(signal) || !interruption.pending { return }

        // iOS may suspend us after a few seconds. A new system notification
        // or foreground transition rechecks the ticket without a keep-alive.
        interruptionCheck = Task { @MainActor [weak self] in
            for index in 0..<32 {
                do {
                    try await Task.sleep(for: .milliseconds(index < 8 ? 400 : 2_000))
                } catch { return }
                guard let self, !Task.isCancelled, self.interruption.pending else { return }
                if self.attemptInterruptionRecovery(.check) { return }
            }
        }
    }

    private func attemptInterruptionRecovery(_ signal: PlaybackInterruption.Signal) -> Bool {
        guard interruption.ready(signal, otherAudio: engine.otherAudioPlaying,
                                 now: ProcessInfo.processInfo.systemUptime) else { return false }
        if isResolvingSource {
            // The existing lookup will continue with the restored play intent.
            currentLoadShouldAutoplay = true
        } else if engine.hasCurrentItem {
            guard engine.resumeInPlace() else { return false }
            currentLoadShouldAutoplay = true
        } else if let source = currentPlaybackSource {
            let generation = loadGeneration
            currentLoadShouldAutoplay = true
            isLoading = true
            Task { @MainActor [weak self] in
                guard let self, self.loadGeneration == generation,
                      self.currentLoadShouldAutoplay, !self.interruption.pending else { return }
                await self.engine.load(source, startAt: self.estimatedProgress(), autoplay: true)
            }
        }
        cancelInterruptionRecovery()
        updateNowPlayingState()
        return true
    }

    private func handlePlaybackClockSample(
        _ sample: AudioPlaybackClockSample
    ) {
        let measuredProgress = clampedPlaybackPosition(
            sample.position
        )
        progress = measuredProgress
        if sample.origin == .periodic {
            playbackTimelineClock.synchronizePeriodic(
                to: measuredProgress,
                rate: sample.rate,
                at: sample.sampledAt,
                duration: playbackDurationLimit
            )
        } else {
            reanchorPlaybackTimeline(
                to: measuredProgress,
                rate: sample.rate,
                at: sample.sampledAt
            )
        }
        updateNowPlayingLyricMetadata()
        updateLyricsLiveActivity()
        updateLyricsNotification()
        let second = Int(measuredProgress)
        if second != lastPersistedSecond {
            lastPersistedSecond = second
            prepareNextTrackIfNeeded()
            persistSnapshot()
        }
        prepareAutoMixIfNeeded()
    }

    private func bindAutoMixCoordinator() {
        autoMixCoordinator.onTransitionBegan = {
            [weak self] context, plan in
            guard let self,
                  context.outgoingSongID
                    == self.currentSong?.id else {
                return
            }
            self.autoMixTransitionKind = plan.kind
            self.autoMixIncomingSongName =
                context.incomingSong.name
            self.autoMixTransitionProgress = 0
        }
        autoMixCoordinator.onTransitionProgress = {
            [weak self] progress in
            guard let self,
                  self.autoMixTransitionProgress != nil else {
                return
            }
            self.autoMixTransitionProgress = progress
        }
        autoMixCoordinator.onTransitionCompleted = {
            [weak self] context in
            self?.completeAutoMixTransition(
                context: context
            )
        }
    }

    private func bindRemoteCommands() {
        nowPlayingSession.onPlay = { [weak self] in
            guard let self else { return }
            if self.engine.hasCurrentItem || self.isLoading {
                self.setLocalPlaybackIntent(true)
            } else {
                Task { @MainActor in await self.retry() }
            }
        }
        nowPlayingSession.onPause = { [weak self] in
            self?.setLocalPlaybackIntent(false)
        }
        nowPlayingSession.onNext = { [weak self] in
            Task { @MainActor in await self?.next() }
        }
        nowPlayingSession.onPrevious = { [weak self] in
            Task { @MainActor in await self?.previous() }
        }
        nowPlayingSession.onSeek = { [weak self] position in
            self?.seek(to: position)
        }
    }

    private func updateNowPlayingState(
        forceNowPlayingLyrics: Bool = false,
        forceLyricsLiveActivity: Bool = false
    ) {
        updateNowPlayingLyricMetadata(
            force: forceNowPlayingLyrics
        )
        updateLyricsLiveActivity(force: forceLyricsLiveActivity)
        updateLyricsNotification()
        nowPlayingSession.updatePlayback(
            position: progress,
            duration: duration,
            isPlaying: isPlaying
        )
    }

    private func updateNowPlayingLyricMetadata(
        force: Bool = false
    ) {
        guard let song = currentSong else { return }
        let lyrics = currentSongLyrics
        let advanceTime = settings.effectiveLyricsAdvanceTime(
            for: lyrics
        )
        let highlightedLyricID = settings.systemNowPlayingLyricsEnabled
            ? LyricPlaybackTimeline.position(
                at: estimatedProgress() + advanceTime,
                in: lyrics
            ).highlightedLyricID
            : nil
        guard force
                || highlightedLyricID
                    != publishedNowPlayingLyricID else {
            return
        }

        let currentLyric = highlightedLyricID.flatMap { lyricID in
            lyrics.first(where: { $0.id == lyricID })
        }
        publishedNowPlayingLyricID = highlightedLyricID
        nowPlayingSession.updateCurrentLyric(
            currentLyric?.text,
            for: song,
            lyricsDisplaySettings: nowPlayingLyricsDisplaySettings
        )
    }

    private func updateLyricsLiveActivity(force: Bool = false) {
        guard let song = currentSong,
              shouldPresentLyricsLiveActivity else {
            publishLyricsLiveActivity(
                .inactive,
                snapshot: nil,
                force: force
            )
            return
        }
        guard settings.lyricsLiveActivityEnabled else {
            publishLyricsLiveActivity(
                .inactive,
                snapshot: nil,
                force: force
            )
            return
        }

        let lyrics = currentSongLyrics
        let adjustedProgress = estimatedProgress()
            + settings.effectiveLyricsAdvanceTime(for: lyrics)
        let position = LyricPlaybackTimeline.position(
            at: adjustedProgress,
            in: lyrics
        )
        let currentLyricIndex = position.highlightedLyricID.flatMap {
            lyricID in
            lyrics.firstIndex(where: { $0.id == lyricID })
        }
        let currentLyric = currentLyricIndex.map { lyrics[$0] }
        let nextLyric: LyricLine? = if let currentLyricIndex {
            lyrics.indices.contains(currentLyricIndex + 1)
                ? lyrics[currentLyricIndex + 1]
                : nil
        } else {
            lyrics.first
        }
        let preferences = LyricsLiveActivityPreferences(
            settings: settings
        )
        let displayText = LyricsLiveActivityFormatter.text(
            songTitle: song.name,
            songArtist: song.artistText,
            currentLyric: currentLyric?.text,
            preferences: preferences
        )
        let artworkURL = preferences.showsArtwork
            ? song.album?.artworkURL
            : nil
        let compactScrollDistance =
            lyricsLiveActivityCompactScrollDistance(
                text: displayText.compact,
                currentLyric: currentLyric,
                nextTransitionTime: position.nextTransitionTime,
                adjustedProgress: adjustedProgress,
                preferences: preferences
            )
        let signature = LyricsLiveActivityPublicationSignature(
            songID: song.id,
            currentLyricID: currentLyric?.id,
            nextLyricID: preferences.showsNextLyric
                ? nextLyric?.id
                : nil,
            isPlaying: isPlaying,
            title: displayText.title,
            subtitle: displayText.subtitle,
            compactText: displayText.compact,
            compactScrollDistancePoints:
                Int(compactScrollDistance.rounded()),
            artworkURL: artworkURL,
            preferences: preferences,
            durationMilliseconds: Int((duration * 1_000).rounded())
        )
        let snapshot = LyricsLiveActivitySnapshot(
            songID: song.id,
            title: displayText.title,
            subtitle: displayText.subtitle,
            compactText: displayText.compact,
            compactScrollDistance: compactScrollDistance,
            nextLyric: preferences.showsNextLyric
                ? nextLyric?.text
                : nil,
            artworkURL: artworkURL,
            presentation: preferences.presentation,
            isPlaying: isPlaying,
            playbackPosition: estimatedProgress(),
            duration: duration,
            staleDate: nil
        )
        publishLyricsLiveActivity(
            .content(signature),
            snapshot: snapshot,
            force: force
        )
    }

    private func updateLyricsNotification(force: Bool = false) {
        let lyrics = currentSongLyrics
        lyricsNotificationController.update(
            song: currentSong,
            lyrics: lyrics,
            playbackTime:
                estimatedProgress()
                    + settings.effectiveLyricsAdvanceTime(
                        for: lyrics
                    ),
            isPlaying: isPlaying,
            force: force
        )
    }

    private var currentSongLyrics: [LyricLine] {
        guard let songID = currentSong?.id,
              nowPlayingLyricsSongID == songID else {
            return []
        }
        return nowPlayingLyrics
    }

    private var shouldPresentLyricsLiveActivity: Bool {
        isPlaying || (isLoading && currentLoadShouldAutoplay)
    }

    private func publishLyricsLiveActivity(
        _ publication: LyricsLiveActivityPublication,
        snapshot: LyricsLiveActivitySnapshot?,
        force: Bool
    ) {
        guard force || publication != publishedLyricsLiveActivity else {
            return
        }
        publishedLyricsLiveActivity = publication
        lyricsLiveActivityController.synchronize(with: snapshot)
    }

    private func lyricsLiveActivityCompactScrollDistance(
        text: String,
        currentLyric: LyricLine?,
        nextTransitionTime: TimeInterval?,
        adjustedProgress: TimeInterval,
        preferences: LyricsLiveActivityPreferences
    ) -> Double {
        let pointSize = preferences.compactTextSize.pointSize
        guard preferences.scrollsCompactText,
              LyricsLiveActivityCompactLayout.requiresScrolling(
                text: text,
                pointSize: pointSize
              )
        else {
            return 0
        }

        guard let currentLyric else { return 0 }
        let startTime = currentLyric.time
        let elapsed = max(adjustedProgress - startTime, 0)
        let scrollDistance =
            LyricsLiveActivityCompactLayout
                .scrollDistanceToRevealEnd(
                    text: text,
                    pointSize: pointSize
                )
        guard scrollDistance > 0 else { return 0 }

        let configuredPause = max(
            preferences.scrollPause,
            0
        )
        let lineEndTime = nextTransitionTime
            ?? currentLyric.duration.map {
                currentLyric.time + $0
            }
        let timing: (pause: TimeInterval, speed: Double) = {
            guard let lineEndTime else {
                return (
                    configuredPause,
                    max(preferences.scrollSpeed, 1)
                )
            }

            let lineDuration = max(
                lineEndTime - currentLyric.time,
                0.25
            )
            let pause = min(
                configuredPause,
                lineDuration * 0.2
            )
            // ActivityKit updates are delivered asynchronously. Keep the
            // completed tail visible long enough for the last page to arrive
            // before the lyric transition.
            let endingHold = min(
                1.25,
                lineDuration * 0.25
            )
            let availableTravelTime = max(
                lineDuration - pause - endingHold,
                0.25
            )
            let requiredSpeed =
                scrollDistance / availableTravelTime
            return (
                pause,
                max(
                    max(preferences.scrollSpeed, requiredSpeed),
                    1
                )
            )
        }()

        let travelDistance = min(
            max(elapsed - timing.pause, 0) * timing.speed,
            scrollDistance
        )
        return travelDistance.rounded()
    }

    private var nowPlayingLyricsDisplaySettings:
        NowPlayingLyricsDisplaySettings {
        NowPlayingLyricsDisplaySettings(
            isEnabled:
                settings.systemNowPlayingLyricsEnabled
                && currentSong?.isPodcastProgram != true,
            titleFormat: settings.systemNowPlayingLyricsTitleFormat,
            subtitleFormat: settings.systemNowPlayingLyricsSubtitleFormat
        )
    }

    private func recordCurrentPlayback(completed: Bool = false) {
        guard hasRecordedCurrentStart,
              let currentSong, currentSong.id > 0,
              !currentSong.isPodcastProgram else {
            return
        }
        historyRecorder.recordPlaybackDuration(
            song: currentSong,
            sourceID: historySourceID,
            playbackTime: estimatedProgress(),
            completed: completed
        )
    }

    private func recordCurrentPlaybackStartIfNeeded() {
        guard !hasRecordedCurrentStart, let currentSong else { return }
        hasRecordedCurrentStart = true
        if isShuffled { shuffle.remember(currentSong.id) }
        guard currentSong.id > 0, !currentSong.isPodcastProgram else { return }
        historyRecorder.recordRecentPlayback(
            song: currentSong,
            sourceID: historySourceID
        )
        downloads.recordPlayback(currentSong)
    }

    private func persistSnapshot() {
        guard !queue.isEmpty else {
            persistence.clear()
            return
        }
        persistence.save(
            PlaybackSnapshot(
                queue: queue,
                currentIndex: currentIndex,
                progress: progress,
                repeatMode: repeatMode.rawValue,
                isShuffled: isShuffled,
                shuffledOrder: playbackQueue.persistedShuffleOrder,
                volume: volume,
                historySourceID: historySourceID,
                heartModeEnabled: isHeartModeActive,
                privateRoamingEnabled: isPrivateRoaming,
                autoplayEnabled: isAutoplayEnabled,
                autoMixEnabled: isAutoMixEnabled,
                queueModeIndicator: queueModeIndicator?.rawValue,
                origins: playbackQueue.origins
            )
        )
    }

    private func updateQueueModeIndicator(
        preferred: QueuePlaybackModeIndicator? = nil
    ) {
        if let preferred, isModeActive(preferred) {
            queueModeIndicator = preferred
            return
        }

        if repeatMode == .one {
            queueModeIndicator = .repeatOne
        } else if repeatMode == .all {
            queueModeIndicator = .repeatAll
        } else if isShuffled {
            queueModeIndicator = .shuffle
        } else if isAutoplayEnabled {
            queueModeIndicator = .autoplay
        } else if isAutoMixEnabled {
            queueModeIndicator = .autoMix
        } else {
            queueModeIndicator = nil
        }
    }

    private func isModeActive(
        _ mode: QueuePlaybackModeIndicator
    ) -> Bool {
        switch mode {
        case .shuffle:
            isShuffled
        case .repeatAll:
            repeatMode == .all
        case .repeatOne:
            repeatMode == .one
        case .autoplay:
            isAutoplayEnabled
        case .autoMix:
            isAutoMixEnabled
        }
    }

    private func appendAutoplayRecommendationsIfNeeded() async {
        guard isAutoplayEnabled, !isPrivateRoaming,
              !isLoadingAutoplayRecommendations,
              playbackQueue.upcomingIndices(wraps: false).isEmpty,
              let currentSong, currentSong.id > 0,
              !currentSong.isPodcastProgram else {
            return
        }

        let generation = loadGeneration
        let revision = playbackQueue.revision
        isLoadingAutoplayRecommendations = true
        defer { isLoadingAutoplayRecommendations = false }

        do {
            let recommendations = try await api.similarSongs(
                id: currentSong.id
            )
            guard generation == loadGeneration, revision == playbackQueue.revision,
                  isAutoplayEnabled, self.currentSong?.id == currentSong.id,
                  !isPrivateRoaming, !isListenTogetherSessionActive else { return }
            let existingSongIDs = Set(queue.map(\.id))
            let newSongs = recommendations.filter {
                !existingSongIDs.contains($0.id)
            }
            playbackQueue.append(
                contentsOf: Array(newSongs.prefix(25)), origin: .automatic
            )
            persistSnapshot()
        } catch is CancellationError {
            return
        } catch {
            return
        }
    }

    private func prepareNextTrackIfNeeded() {
        guard isPlaying, !isAutoMixEnabled, repeatMode != .one,
              currentSong?.isPodcastProgram == false,
              duration > progress, duration - progress <= 12,
              let index = playbackQueue.nextIndex(wraps: repeatMode == .all),
              queue.indices.contains(index) else { return }
        let next = queue[index]
        guard !next.isPodcastProgram, next.id != prefetchedSongID else { return }
        nextPreparation?.cancel()
        preparedStream = nil
        prefetchedSongID = next.id
        if let url = downloads.downloadedFileURL(songID: next.id), url.isFileURL {
            nextPreparation = Task.detached(priority: .utility) {
                guard !Task.isCancelled, let file = try? FileHandle(forReadingFrom: url) else { return }
                defer { try? file.close() }
                if !Task.isCancelled { _ = try? file.read(upToCount: 256 * 1024) }
            }
            return
        }

        // Resolve only the next URL while the outgoing stream still plays.
        // This must not start another audio connection, decoder or play count.
        guard currentPlaybackSource?.url.isFileURL == false, !api.isOffline,
              currentSong?.musicSource == nil, next.musicSource == nil,
              next.id > 0, next.id != currentSong?.id else { return }
        let quality = api.playbackQuality
        let cookie = settings.cookie
        nextPreparation = Task(priority: .utility) { @MainActor [weak self, api] in
            guard !Task.isCancelled, let source = try? await api.playbackSource(for: next),
                  !Task.isCancelled, let self, self.prefetchedSongID == next.id,
                  self.settings.cookie == cookie, api.playbackQuality == quality else { return }
            self.preparedStream = PreparedStream(id: next.id, quality: quality, cookie: cookie, source: source)
        }
    }

    private func prepareAutoMixIfNeeded() {
        guard isAutoMixEnabled, isPlaying else { return }
        let nextSong = playbackQueue.nextIndex(wraps: repeatMode == .all).flatMap {
            queue.indices.contains($0)
                ? queue[$0]
                : nil
        }
        autoMixCoordinator.prepareIfNeeded(
            isEnabled:
                isAutoMixEnabled
                && currentSong?.isPodcastProgram != true
                && nextSong?.isPodcastProgram != true,
            isPlaying: isPlaying,
            repeatsCurrentSong: repeatMode == .one,
            outgoingSong: currentSong,
            outgoingSource: currentPlaybackSource,
            outgoingSourceIsDownloaded:
                isUsingDownloadedSource,
            outgoingDuration: duration,
            outgoingProgress: estimatedProgress(),
            incomingSong: nextSong,
            configuration: settings.autoMix.configuration
        )
    }

    private func cancelAutoMixPreparation() {
        nextPreparation?.cancel()
        nextPreparation = nil
        prefetchedSongID = nil
        autoMixTransitionProgress = nil
        autoMixTransitionKind = nil
        autoMixIncomingSongName = nil
        autoMixCoordinator.cancel()
    }

    private func completeAutoMixTransition(
        context: PreparedAutoMixContext
    ) {
        guard context.outgoingSongID == currentSong?.id else {
            cancelAutoMixPreparation()
            return
        }

        recordCurrentPlayback(completed: true)
        guard playbackQueue.move(
            by: 1,
            wraps: repeatMode == .all
        ),
              playbackQueue.currentSong?.id
                == context.incomingSong.id else {
            cancelAutoMixPreparation()
            return
        }

        loadGeneration += 1
        let generation = loadGeneration
        cancelInterruptionRecovery()
        currentSong = context.incomingSong
        resolveCurrentSongAudioAvailability(
            for: context.incomingSong,
            generation: generation
        )
        resetBeatAnalysis()
        currentPlaybackSource = context.source
        effectivePlaybackQuality = context.source.quality
        isUsingDownloadedSource =
            context.sourceIsDownloaded
        currentLoadShouldAutoplay = true
        isResolvingSource = false
        isLoading = engine.state == .loading
        isPlaying = engine.state == .playing
        playbackIssue = nil
        hasRecordedCurrentStart = false
        lastPersistedSecond = Int(progress)
        nowPlayingLyricsSongID = nil
        nowPlayingLyrics = []
        publishedNowPlayingLyricID = nil
        publishedLyricsLiveActivity = nil

        autoMixTransitionProgress = nil
        autoMixTransitionKind = nil
        autoMixIncomingSongName = nil

        nowPlayingSession.setSong(
            context.incomingSong,
            duration: duration,
            queueIndex: currentIndex,
            queueCount: queue.count,
            lyricsDisplaySettings:
                nowPlayingLyricsDisplaySettings
        )
        if isPlaying {
            recordCurrentPlaybackStartIfNeeded()
        }
        updateNowPlayingState(
            forceNowPlayingLyrics: true,
            forceLyricsLiveActivity: true
        )
        persistSnapshot()
        scheduleBeatAnalysisIfNeeded()
        prepareAutoMixIfNeeded()
    }

    private func resolveCurrentSongAudioAvailability(
        for song: Song,
        generation: Int
    ) {
        audioAvailabilityTask?.cancel()
        guard song.id > 0, !downloads.contains(songID: song.id) else {
            currentSongAudioAvailability = song.audioAvailability
            isResolvingCurrentSongAudioAvailability = false
            return
        }
        if let detailedSong = detailedPlaybackSongs[song.id] {
            currentSongAudioAvailability =
                detailedSong.audioAvailability
            isResolvingCurrentSongAudioAvailability = false
            audioAvailabilityTask = nil
            return
        }

        currentSongAudioAvailability = song.audioAvailability
        isResolvingCurrentSongAudioAvailability = true
        audioAvailabilityTask = Task { @MainActor [weak self] in
            guard let api = self?.api else { return }
            let detailedSong: Song?
            do {
                detailedSong = try await api.songDetails(
                    ids: [song.id]
                ).first
            } catch is CancellationError {
                return
            } catch {
                detailedSong = nil
            }
            guard let self,
                  !Task.isCancelled,
                  generation == loadGeneration,
                  currentSong?.id == song.id else { return }
            if let detailedSong {
                detailedPlaybackSongs[song.id] = detailedSong
                currentSongAudioAvailability =
                    detailedSong.audioAvailability
            }
            isResolvingCurrentSongAudioAvailability = false
            audioAvailabilityTask = nil
        }
    }
}
