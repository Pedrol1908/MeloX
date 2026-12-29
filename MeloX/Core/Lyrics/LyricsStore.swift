import Foundation
import Observation

@MainActor
@Observable
final class LyricsStore {
    private(set) var songID: Int?
    private(set) var lyrics: [LyricLine] = [] {
        didSet {
            interludeCandidates = LyricInterludeTimeline.candidates(in: lyrics)
            hasWordTiming = lyrics.contains(where: \.isSyllableSynced)
        }
    }
    private(set) var hasWordTiming = false
    private(set) var interludeCandidates: [LyricInterlude] = []
    private(set) var plainText: String?
    private(set) var source: LyricSource?
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    @ObservationIgnored
    private let service: LyricsService

    @ObservationIgnored
    private var loadGeneration = 0

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var original: ResolvedLyrics?
    @ObservationIgnored private var processingTask: Task<Void, Never>?

    init(service: LyricsService, settings: AppSettings) {
        self.service = service
        self.settings = settings
    }

    // A fast NetEase response may be followed by a richer TTML document.
    // Always reprocess the last source, never the already filtered text.
    private func receive(_ incoming: ResolvedLyrics) {
        guard incoming != original else { return }
        original = incoming
        startProcessing()
    }

    private func startProcessing() {
        processingTask?.cancel()
        guard let original else { return }
        let options = settings.melismaProcessing
        processingTask = Task { [weak self] in
            let result = await options.process(original)
            guard let self, !Task.isCancelled else { return }
            self.lyrics = result.lines
            self.plainText = result.plainText
            self.source = result.source
            self.errorMessage = result.lines.isEmpty && result.plainText == nil
                ? L10n.string("ui.error.lyrics.unavailable") : nil
            self.isLoading = false
        }
    }

    func reprocess() async {
        guard original != nil else { return }
        startProcessing()
        await processingTask?.value
    }

    func load(for song: Song?) async {
        loadGeneration += 1
        let generation = loadGeneration
        processingTask?.cancel()
        processingTask = nil
        original = nil

        songID = song?.id
        lyrics = []
        plainText = nil
        source = nil
        errorMessage = nil
        isLoading = song != nil

        guard let song else { return }

        #if DEBUG && targetEnvironment(simulator)
        if MeloXDesignPreview.isEnabled {
            lyrics = MeloXDesignPreview.lyricLines
            isLoading = false
            return
        }
        #endif

        do {
            let loaded = try await service.load(
                for: LyricsSongMetadata(song: song)
            ) { [weak self] update in
                guard let self, generation == self.loadGeneration else {
                    return
                }
                self.receive(update)
            }
            try Task.checkCancellation()
            guard generation == loadGeneration else { return }

            receive(loaded)
            await processingTask?.value
        } catch is CancellationError {
            return
        } catch {
            guard generation == loadGeneration else { return }
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    func fetch(for song: Song) async throws -> [LyricLine] {
        let resolved = try await service.load(
            for: LyricsSongMetadata(song: song),
            onUpdate: { _ in }
        )
        let result = await settings.melismaProcessing.process(resolved)
        try Task.checkCancellation()
        return result.lines
    }
}
