import SwiftUI

struct PlaylistTrackList: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.musicCollectionPalette) private var collectionPalette
    @State private var window = PlaylistTrackWindow()
    let tracks: [Song]
    let searchQuery: String
    let sourceID: Int
    let albumArtworkURL: URL?
    var isAlbum = false
    @Environment(\.musicCollectionDetailMetrics) private var metrics
    var onPlaySong: ((Song) async -> Void)?
    var onRemoveSong: ((Song) -> Void)?
    var downloadSelection: MusicCollectionDownloadCoordinator?
    var highlightedSongID: Int?

    var body: some View {
        let numberedAlbum = isAlbum && !metrics.usesAdaptiveHeader
        let showsArtwork = settings.showsCollectionTrackArtwork && !numberedAlbum
        let keywords = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        // Preserve original numbering in search results without allocating a
        // second copy of every song on the common, unfiltered path.
        let matches: [Int]? = keywords.isEmpty ? nil : tracks.indices.filter {
            musicCollectionTrackMatches(tracks[$0], keywords: keywords)
        }
        let visibleTracks = matches.map { indices in indices.map { tracks[$0] } } ?? tracks
        if visibleTracks.isEmpty {
            ContentUnavailableView("ui.songs.empty", systemImage: "music.note.list")
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, minHeight: 180)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(visibleTracks.enumerated(), id: \.element.id) { position, song in
                    // Keep a single lazy-stack child for each song, including the separator.
                    VStack(spacing: 0) {
                        PlaylistTrackRow(
                            window: window,
                            position: position,
                            song: song,
                            tracks: visibleTracks,
                            sourceID: sourceID,
                            index: matches?[position] ?? position,
                            showsArtwork: showsArtwork,
                            numberedAlbum: numberedAlbum,
                            albumArtworkURL: albumArtworkURL,
                            downloadSelection: downloadSelection,
                            onPlaySong: keywords.isEmpty ? onPlaySong : nil,
                            onRemoveSong: onRemoveSong,
                            isHighlighted: highlightedSongID == song.id
                        )

                        if position < visibleTracks.count - 1 {
                            (collectionPalette?.separatorColor ?? Color.primary.opacity(0.19))
                                .frame(height: 1)
                                .padding(
                                    .leading,
                                    (showsArtwork ? 80 : 52)
                                        + (isSelectingDownloads ? 36 : 0)
                                )
                                .padding(.trailing, 20)
                        }
                    }
                    .id(song.id)
                }
            }
            .modifier(PlaylistTrackUpdates(window: window, tracks: visibleTracks,
                                           showsArtwork: showsArtwork, fallback: albumArtworkURL))
        }
    }

    private var isSelectingDownloads: Bool {
        downloadSelection?.isSelecting == true
    }
}

struct PlaylistTrackRow: View {
    let window: PlaylistTrackWindow
    let position: Int
    let song: Song
    let tracks: [Song]
    let sourceID: Int?
    let index: Int
    let showsArtwork: Bool
    var numberedAlbum = false
    let albumArtworkURL: URL?
    let downloadSelection: MusicCollectionDownloadCoordinator?
    let onPlaySong: ((Song) async -> Void)?
    let onRemoveSong: ((Song) -> Void)?
    let isHighlighted: Bool

    @Environment(\.openMusicRoute) private var openMusicRoute
    @Environment(PlayerStore.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(DownloadStore.self) private var downloads
    @Environment(AppSettings.self) private var settings
    @Environment(\.musicCollectionDetailMetrics) private var detailMetrics

    @Environment(\.musicCollectionPalette) private var collectionPalette
    @State private var indicator = PlaylistTrackIndicator()
    @State private var presentedSheet: PlaylistSongSheet?

    private var isCurrentSong: Bool {
        indicator.isCurrent
    }

    private var isSelectingDownloads: Bool {
        downloadSelection?.isSelecting == true
    }

    private var isSelectedForDownload: Bool {
        downloadSelection?.selectedSongIDs.contains(song.id) == true
    }

    private var canSelectForDownload: Bool {
        !downloads.contains(songID: song.id)
            && !downloads.isDownloading(songID: song.id)
    }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: primaryAction) {
                HStack(spacing: 12) {
                    if isSelectingDownloads {
                        Image(
                            systemName: isSelectedForDownload
                                ? "checkmark.circle.fill"
                                : "circle"
                        )
                        .font(.title3)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(
                            canSelectForDownload ? .primary : .tertiary
                        )
                        .frame(width: 24)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)
                    }

                    if showsArtwork {
                        ArtworkImage(url: PlaylistTrackWindow.artworkURL(for: song, fallback: albumArtworkURL),
                                     cornerRadius: 5, showsProgress: false, cancelOnDisappear: true)
                            .frame(width: PlaylistTrackWindow.artworkSide, height: PlaylistTrackWindow.artworkSide)
                            .overlay {
                                if isCurrentSong && !isSelectingDownloads {
                                    RoundedRectangle(cornerRadius: 5).fill(.black.opacity(0.43))
                                    CollectionPlaybackBars().foregroundStyle(.white)
                                }
                            }
                    } else {
                        trackNumberOrPlaybackStatus
                            .frame(width: 20)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        song.markedTitle
                            .font(.body.weight(usesWideTrackColumns ? .medium : .semibold))
                            .foregroundStyle(collectionPalette?.primaryColor ?? Color.primary)
                            .lineLimit(1)

                        if !usesWideTrackColumns {
                            Text(song.artistText)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(collectionPalette?.secondaryColor ?? Color.primary.opacity(0.74))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if usesWideTrackColumns {
                        Text(song.artistText)
                            .font(.body)
                            .foregroundStyle(collectionPalette?.secondaryColor ?? Color.secondary)
                            .lineLimit(1)
                            .frame(width: detailMetrics.viewport.width * 0.25, alignment: .leading)
                        Text(song.durationText)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(collectionPalette?.secondaryColor ?? Color.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isSelectingDownloads && !canSelectForDownload)
            .accessibilityLabel(primaryActionAccessibilityLabel)
            .accessibilityValue(primaryActionAccessibilityValue)
            .accessibilityIdentifier("collection-track-\(song.id)")

            if settings.isContentFeatureEnabled(.downloads) {
                if downloads.isDownloading(songID: song.id) {
                    ProgressView()
                        .controlSize(.mini)
                        .accessibilityLabel("ui.downloads.downloading")
                } else if downloads.contains(songID: song.id) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.caption)
                        .foregroundStyle(collectionPalette?.iconColor ?? Color.secondary)
                        .accessibilityLabel("ui.downloads.downloaded")
                }
            }

            if !isSelectingDownloads {
                Menu {
                    Button {
                        Task { await player.playNext(song) }
                    } label: {
                        Label(
                            "ui.player.play_next",
                            systemImage:
                                "text.line.first.and.arrowtriangle.forward"
                        )
                    }

                    if settings.isContentFeatureEnabled(.downloads) {
                        if downloads.isDownloading(songID: song.id) {
                            Button {
                                downloads.cancel(songID: song.id)
                            } label: {
                                Label("ui.downloads.cancel", systemImage: "xmark.circle")
                            }
                        } else if downloads.contains(songID: song.id) {
                            Button(role: .destructive) {
                                downloads.remove(songID: song.id)
                            } label: {
                                Label("ui.downloads.delete", systemImage: "trash")
                            }
                        } else {
                            Menu {
                                ForEach(MusicQuality.allCases) { quality in
                                    Button(quality.title) {
                                        downloads.start(song, quality: quality)
                                    }
                                }
                            } label: {
                                Label("ui.downloads.download_song", systemImage: "arrow.down.circle")
                            }
                        }
                    }

                    Button {
                        openMusicRoute(.song(song))
                    } label: {
                        Label("ui.song.credits.title", systemImage: "info.circle")
                    }

                    Button {
                        library.toggle(song: song)
                    } label: {
                        Label(
                            library.contains(song: song)
                                ? L10n.string("ui.song.unlike")
                                : L10n.string("ui.song.like"),
                            systemImage: library.contains(song: song) ? "heart.slash" : "heart"
                        )
                    }

                    Button {
                        presentedSheet = .comments(song)
                    } label: {
                        Label("ui.comments.title", systemImage: "bubble.left.and.bubble.right")
                    }

                    Button {
                        presentedSheet = .addToPlaylist(song)
                    } label: {
                        Label("ui.playlists.add_to", systemImage: "text.badge.plus")
                    }

                    if let onRemoveSong {
                        Divider()
                        Button("ui.playlists.remove_song", systemImage: "minus.circle", role: .destructive) {
                            onRemoveSong(song)
                        }
                    }

                    Menu {
                        NeteaseShareMenuContent(resource: .song(song))
                    } label: {
                        Label("ui.common.share", systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.heavy))
                        .foregroundStyle(collectionPalette?.iconColor ?? Color.primary.opacity(0.84))
                        .frame(width: 42, height: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel(L10n.format("ui.song.more_actions", song.name))
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, usesWideTrackColumns ? 8 : 13)
        .padding(.vertical, showsArtwork ? 4 : 8)
        .frame(minHeight: showsArtwork ? 56 : 60)
        .overlay(alignment: .leading) {
            if numberedAlbum && !isSelectingDownloads && library.contains(song: song) {
                Image(systemName: "star.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(collectionPalette?.iconColor ?? Color.secondary)
                    .padding(.leading, 6)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
        }
        .background(isHighlighted ? Color.accentColor.opacity(0.16) : .clear)
        .musicMatchedTransitionSource(for: .song(song))
        .accessibilityElement(children: .contain)
        .onAppear { window.appear(indicator, songID: song.id, position: position) }
        .onChange(of: position) { _, next in window.move(indicator, songID: song.id, position: next) }
        .onDisappear { window.disappear(indicator) }
        .sheet(item: $presentedSheet) { sheet in
            switch sheet {
            case .comments(let selectedSong):
                SongCommentsSheet(song: selectedSong)
            case .addToPlaylist(let selectedSong):
                AddToPlaylistSheet(song: selectedSong)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    @ViewBuilder
    private var trackNumberOrPlaybackStatus: some View {
        if isCurrentSong && !isSelectingDownloads {
            CollectionPlaybackBars()
                .foregroundStyle(collectionPalette?.primaryColor ?? Color.primary)
        } else {
            let number = numberedAlbum ? (song.trackNumber ?? 0) : 0
            Text((number > 0 ? number : index + 1).formatted(.number.locale(L10n.locale)))
                .font(.body.weight(.medium).monospacedDigit())
                .foregroundStyle(collectionPalette?.secondaryColor ?? Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
    }

    private var usesWideTrackColumns: Bool {
        detailMetrics.usesAdaptiveHeader
            && detailMetrics.viewport.width >= 720
            && !detailMetrics.usesAccessibilityText
    }

    private var primaryActionAccessibilityLabel: String {
        L10n.format(
            "ui.accessibility.song_and_artist",
            song.accessibleName,
            song.artistText
        )
    }

    private var primaryActionAccessibilityValue: String {
        guard isSelectingDownloads else {
            return isCurrentSong ? L10n.string("ui.player.now_playing") : ""
        }
        if !canSelectForDownload {
            return downloads.contains(songID: song.id)
                ? L10n.string("ui.downloads.downloaded")
                : L10n.string("ui.downloads.downloading")
        }
        return isSelectedForDownload
            ? L10n.string("ui.common.selected")
            : L10n.string("ui.common.not_selected")
    }

    private func primaryAction() {
        if isSelectingDownloads {
            guard canSelectForDownload else { return }
            withAnimation(.easeInOut(duration: 0.15)) {
                downloadSelection?.toggleSelection(songID: song.id)
            }
        } else {
            playOrPause()
        }
    }

    private func playOrPause() {
        if player.currentSong?.id == song.id {
            player.togglePlayback()
        } else if let onPlaySong {
            Task { await onPlaySong(song) }
        } else {
            Task { await player.play(song, in: tracks, sourceID: sourceID) }
        }
    }
}

/// Only the visible playing row subscribes to the decoder's shared spectrum.
private struct CollectionPlaybackBars: View {
    @Environment(PlayerStore.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    @State private var levels: [Float] = [0, 0, 0, 0, 0]

    var body: some View {
        let animated = player.isPlaying && !reduceMotion && phase == .active
        let still: [Float] = player.isPlaying ? [0.36, 0.72, 1, 0.6, 0.32] : [0, 0, 0, 0, 0]
        bars(animated ? levels : still)
            .frame(width: 16, height: 14)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: animated) {
                guard animated else { return }
                player.beginAudioSpectrumObservation()
                defer { player.endAudioSpectrumObservation() }
                var previous = SIMD3<Float>.zero
                while !Task.isCancelled {
                    let bands = player.currentAudioSpectrum.meter
                    // Offset the two trailing columns by one sample so a kick
                    // or snare propagates across the five bars.
                    levels = [bands.z * 0.82, bands.y, bands.x,
                              previous.x * 0.40 + previous.y * 0.55, previous.z * 0.72]
                    previous = bands
                    do { try await Task.sleep(for: .milliseconds(40)) } catch { break }
                }
            }
    }

    private func bars(_ levels: [Float]) -> some View {
        HStack(spacing: 1.5) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule().frame(width: 2, height: 3 + 11 * CGFloat(levels[index]))
            }
        }
    }
}

private enum PlaylistSongSheet: Identifiable {
    case comments(Song)
    case addToPlaylist(Song)

    var id: String {
        switch self {
        case .comments(let song):
            "comments-\(song.id)"
        case .addToPlaylist(let song):
            "add-to-playlist-\(song.id)"
        }
    }
}
