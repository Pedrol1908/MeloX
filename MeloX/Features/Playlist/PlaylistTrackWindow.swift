import Nuke
import Observation
import SwiftUI

/// Only the previous and next playing rows need a new playback indicator.
/// Keep the player observation outside the row bodies (including VoiceOver).
@MainActor @Observable
final class PlaylistTrackIndicator {
    fileprivate(set) var isCurrent = false
}

@MainActor
final class PlaylistTrackWindow {
    static let artworkSide: CGFloat = 48

    struct Source: Equatable {
        let tracks: [Song]
        let fallback: URL?
    }

    private struct Row {
        let indicator: PlaylistTrackIndicator
        let songID: Int
        let position: Int
    }

    private var rows: [ObjectIdentifier: Row] = [:]
    private var currentID: Int?
    private var source: Source?
    private var lastVisible: ClosedRange<Int>?
    private var forward = true
    private var pending: Task<Void, Never>?
    private var requested: Set<URL> = []
    private lazy var prefetcher = ImagePrefetcher(maxConcurrentRequestCount: 2)

    func appear(_ indicator: PlaylistTrackIndicator, songID: Int, position: Int) {
        rows[ObjectIdentifier(indicator)] = Row(indicator: indicator, songID: songID, position: position)
        let current = songID == currentID
        if indicator.isCurrent != current { indicator.isCurrent = current }
        schedule()
    }

    func move(_ indicator: PlaylistTrackIndicator, songID: Int, position: Int) {
        guard rows[ObjectIdentifier(indicator)] != nil else { return }
        appear(indicator, songID: songID, position: position)
    }

    func disappear(_ indicator: PlaylistTrackIndicator) {
        rows[ObjectIdentifier(indicator)] = nil
        schedule()
    }

    func setCurrent(_ id: Int?) {
        guard id != currentID else { return }
        let previous = currentID
        currentID = id
        for row in rows.values where row.songID == previous || row.songID == id {
            row.indicator.isCurrent = row.songID == id
        }
    }

    func setSource(_ source: Source?) {
        self.source = source
        if source == nil {
            pending?.cancel()
            pending = nil
            lastVisible = nil
            forward = true
            if !requested.isEmpty { prefetcher.stopPrefetching() }
            requested.removeAll()
        } else {
            schedule()
        }
    }

    /// Coalesce row appearances in one layout pass. The task reads the newest
    /// data at execution time, so filtering and pagination cannot use old indices.
    private func schedule() {
        guard source != nil, pending == nil else { return }
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(32)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.pending = nil
            self.refresh()
        }
    }

    private func refresh() {
        guard let source else { return }
        var first = source.tracks.count
        var last = -1
        for row in rows.values {
            guard source.tracks.indices.contains(row.position),
                  source.tracks[row.position].id == row.songID else { continue }
            first = min(first, row.position)
            last = max(last, row.position)
        }
        guard first <= last else {
            lastVisible = nil
            updateRequests([])
            return
        }
        if let lastVisible {
            if last > lastVisible.upperBound { forward = true }
            else if first < lastVisible.lowerBound { forward = false }
        }
        lastVisible = first...last
        updateRequests(Self.candidates(in: source.tracks, visible: first...last,
                                       forward: forward, fallback: source.fallback))
    }

    static func artworkURL(for song: Song, fallback: URL?) -> URL? {
        song.album?.artworkURL(dimension: 160) ?? fallback
    }

    static func candidates(in tracks: [Song], visible: ClosedRange<Int>,
                           forward: Bool, fallback: URL?) -> [URL] {
        guard tracks.indices.contains(visible.lowerBound), tracks.indices.contains(visible.upperBound) else { return [] }
        let before = tracks[..<visible.lowerBound].suffix(forward ? 2 : 6).reversed()
        let after = tracks[(visible.upperBound + 1)...].prefix(forward ? 6 : 2)
        var seen = Set<URL>()
        var urls: [URL] = []
        func append(_ song: Song) {
            if let url = artworkURL(for: song, fallback: fallback), seen.insert(url).inserted {
                urls.append(url)
            }
        }
        if forward {
            for song in after { append(song) }
            for song in before { append(song) }
        } else {
            for song in before { append(song) }
            for song in after { append(song) }
        }
        return urls
    }

    private func updateRequests(_ urls: [URL]) {
        let next = Set(urls)
        guard next != requested else { return }
        let side = Self.artworkSide
        let size = CGSize(width: side, height: side)
        let stale = requested.subtracting(next).compactMap { ArtworkImage.thumbnailRequest(url: $0, size: size) }
        let added = urls.filter { !requested.contains($0) }.compactMap { ArtworkImage.thumbnailRequest(url: $0, size: size) }
        requested = next
        if !stale.isEmpty { prefetcher.stopPrefetching(with: stale) }
        if !added.isEmpty { prefetcher.startPrefetching(with: added) }
    }
}

/// One observer and one low-priority thumbnail queue per list. Nuke coalesces
/// these requests with regular visible rows using the same ImageRequest.
struct PlaylistTrackUpdates: ViewModifier {
    let window: PlaylistTrackWindow
    let tracks: [Song]
    let showsArtwork: Bool
    let fallback: URL?
    @Environment(PlayerStore.self) private var player
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        let source: PlaylistTrackWindow.Source? = showsArtwork && phase == .active
            ? .init(tracks: tracks, fallback: fallback) : nil
        content
            .onChange(of: player.currentSong?.id, initial: true) { _, id in window.setCurrent(id) }
            .onAppear { window.setSource(source) }
            .onChange(of: source) { _, value in window.setSource(value) }
            .onDisappear { window.setSource(nil) }
    }
}
