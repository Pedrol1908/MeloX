import SwiftUI

struct PlaylistDetailContent: View {
    let playlist: Playlist
    let toplistSummary: Playlist?
    let palette: ArtworkDetailPalette
    let blurredBackdropImage: CGImage?
    let searchQuery: String
    let isLoading: Bool
    let failureMessage: String?
    let hasMoreTracks: Bool
    let loadedTrackOffset: Int
    let isLoadingMoreTracks: Bool
    let loadMoreTracksError: String?
    let isPreparingPlayback: Bool
    let downloadCoordinator: MusicCollectionDownloadCoordinator?
    let onRetry: () -> Void
    let onRefresh: () async -> Void
    let onLoadMore: () async -> Void
    let onPlayAll: (Bool) async -> Void
    var onPlaySong: ((Song) async -> Void)?
    var onRemoveSong: ((Song) -> Void)?
    var highlightedSongID: Int?
    var downloadAction: MusicCollectionDownloadAction?

    @Environment(LibraryStore.self) private var library
    private var usesToplistLayout: Bool {
        toplistSummary != nil || playlist.isOfficialToplist
    }

    private var artworkURL: URL? {
        playlist.artworkURL ?? toplistSummary?.artworkURL
    }

    var body: some View {
        MusicCollectionDetailLayoutView(
            palette: palette,
            blurredBackdropImage: blurredBackdropImage,
            extendsPhoneHeaderUnderToolbar: usesToplistLayout,
            onRefresh: onRefresh
        ) {
            if usesToplistLayout {
                ToplistDetailHero(
                    playlist: playlist,
                    summary: toplistSummary,
                    artworkURL: artworkURL,
                    palette: palette,
                    isPreparingPlayback: isPreparingPlayback,
                    onPlayAll: onPlayAll
                )
            } else {
                StandardMusicCollectionDetailHero(
                    artworkURL: playlist.artworkURL,
                    title: playlist.name,
                    subtitle: playlist.creator?.nickname ?? L10n.string("ui.service.netease_cloud_music"),
                    metadataText: standardMetadata,
                    descriptionText: playlist.nonemptyDescription,
                    tracks: playlist.tracks,
                    sourceID: playlist.id,
                    isSaved: library.contains(playlist: playlist),
                    isPreparingPlayback: isPreparingPlayback,
                    onToggleSaved: {
                        library.toggle(playlist: playlist)
                    },
                    onPlayAll: onPlayAll,
                    downloadAction: downloadAction
                )
            }

        } tracks: {
            MusicCollectionTrackContent(
                tracks: playlist.tracks,
                searchQuery: searchQuery,
                sourceID: playlist.id,
                loadingTitle: usesToplistLayout
                    ? L10n.string("ui.toplists.loading")
                    : L10n.string("ui.playlists.loading"),
                isLoading: isLoading,
                failureMessage: failureMessage,
                hasMoreTracks: hasMoreTracks,
                loadedTrackOffset: loadedTrackOffset,
                isLoadingMoreTracks: isLoadingMoreTracks,
                loadMoreTracksError: loadMoreTracksError,
                downloadSelection: downloadCoordinator,
                onRetry: onRetry,
                onLoadMore: onLoadMore,
                onPlaySong: onPlaySong,
                onRemoveSong: onRemoveSong,
                highlightedSongID: highlightedSongID
            )
            if !usesToplistLayout && !isLoading && failureMessage == nil {
                Text(standardMetadata)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(palette.collection?.secondaryColor ?? Color.secondary)
                    .padding(.top, 16)
            }
        }
        .foregroundStyle(.primary)
    }

    private var standardMetadata: String {
        let count = playlist.trackCount > 0
            ? playlist.trackCount
            : playlist.tracks.count
        return L10n.format(
            "ui.playlists.metadata",
            count,
            playlist.playCount.compactPlayCount
        )
    }
}

struct MusicCollectionTrackContent: View {
    let tracks: [Song]
    let searchQuery: String
    let sourceID: Int
    var albumArtworkURL: URL? = nil
    var isAlbum = false
    let loadingTitle: String
    let isLoading: Bool
    let failureMessage: String?
    var hasMoreTracks = false
    var loadedTrackOffset = 0
    var isLoadingMoreTracks = false
    var loadMoreTracksError: String?
    var downloadSelection: MusicCollectionDownloadCoordinator? = nil
    let onRetry: () -> Void
    var onLoadMore: () async -> Void = {}
    var onPlaySong: ((Song) async -> Void)?
    var onRemoveSong: ((Song) -> Void)?
    var highlightedSongID: Int?

    var body: some View {
        Group {
            if isLoading {
                ProgressView(loadingTitle)
                    .tint(.primary)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 180)
            } else if let failureMessage {
                ConnectionUnavailableView(
                    message: failureMessage,
                    retry: onRetry
                )
                .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                VStack(spacing: 0) {
                    PlaylistTrackList(
                        tracks: tracks,
                        searchQuery: searchQuery,
                        sourceID: sourceID,
                        albumArtworkURL: albumArtworkURL,
                        isAlbum: isAlbum,
                        onPlaySong: onPlaySong,
                        onRemoveSong: onRemoveSong,
                        downloadSelection: downloadSelection,
                        highlightedSongID: highlightedSongID
                    )

                    if hasMoreTracks {
                        MusicCollectionPaginationFooter(
                            isLoading: isLoadingMoreTracks,
                            failureMessage: loadMoreTracksError,
                            loadToken: loadedTrackOffset,
                            action: onLoadMore
                        )
                    }
                }
            }
        }
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.2), value: isLoading)
        .animation(.easeInOut(duration: 0.2), value: failureMessage)
    }
}

struct StandardMusicCollectionDetailHero: View {
    @Environment(\.musicCollectionPalette) private var colors
    @Environment(\.musicCollectionDetailMetrics) private var detailMetrics
    let artworkURL: URL?
    let title: String
    let subtitle: String
    let metadataText: String
    var descriptionText: String? = nil
    let tracks: [Song]
    let sourceID: Int
    let isSaved: Bool
    var isPreparingPlayback = false
    let onToggleSaved: () -> Void
    var onPlayAll: ((Bool) async -> Void)? = nil
    var downloadAction: MusicCollectionDownloadAction?
    var isAlbum = false
    var quality: MusicQuality?

    @ViewBuilder
    var body: some View {
        if detailMetrics.usesAdaptiveHeader {
            AdaptiveMusicCollectionHero(
                artworkURL: artworkURL,
                title: title,
                subtitle: subtitle,
                metadataText: metadataText,
                descriptionText: descriptionText,
                tracks: tracks,
                sourceID: sourceID,
                isSaved: isSaved,
                isPreparingPlayback: isPreparingPlayback,
                onToggleSaved: onToggleSaved,
                onPlayAll: onPlayAll
            )
        } else {
            standardHero
        }
    }

    private var standardHero: some View {
        VStack(spacing: 0) {
            MusicCollectionPhoneHeader(
                title: title, subtitle: subtitle, metadataText: isAlbum ? metadataText : "", quality: quality
            ) {
                ArtworkImage(url: artworkURL, cornerRadius: 10, showsProgress: false)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)
                    }
            } actions: {
                MusicCollectionPrimaryActions(
                    tracks: tracks,
                    sourceID: sourceID,
                    isSaved: isSaved,
                    isPreparingPlayback: isPreparingPlayback,
                    onToggleSaved: onToggleSaved,
                    onPlayAll: onPlayAll,
                    downloadAction: downloadAction
                )
            }

            if isAlbum, let descriptionText {
                ExpandablePlaylistDescription(description: descriptionText, previewLines: 2)
                    .padding(.bottom, 18)
            }
            (colors?.separatorColor ?? Color.primary.opacity(0.19))
                .frame(height: 1).padding(.horizontal, 20)
        }
    }
}

struct MusicCollectionPhoneHeader<Artwork: View, Actions: View>: View {
    @Environment(\.musicCollectionPalette) private var colors
    var compact = false
    let title: String
    let subtitle: String
    let metadataText: String
    var quality: MusicQuality?
    @ViewBuilder let artwork: () -> Artwork
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: 0) {
            artwork()
                .containerRelativeFrame(.horizontal) { width, _ in
                    compact ? min(width * 0.61, 268) : min(width * 0.695, 320)
                }
                .shadow(color: .black.opacity(0.18), radius: 18, y: 10)

            Text(title)
                .font(.title2.weight(compact ? .bold : .heavy))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.top, compact ? 17 : 22)
                .padding(.horizontal, 24)

            Text(subtitle)
                .font(compact ? .body.weight(.medium) : .title3.weight(.semibold))
                .lineLimit(1)
                .padding(.top, 3)
                .padding(.horizontal, 20)

            if !metadataText.isEmpty || quality != nil {
                HStack(spacing: 4) {
                    if !metadataText.isEmpty { Text(metadataText) }
                    if let quality {
                        if !metadataText.isEmpty { Text("·") }
                        Image(systemName: "waveform").accessibilityHidden(true)
                        Text(quality == .hiResolution
                             ? L10n.string("ui.album.hi_res_lossless") : quality.title)
                    }
                }
                .font(compact ? .footnote.weight(.medium) : .caption.weight(.bold))
                .foregroundStyle(colors?.secondaryColor ?? Color.primary.opacity(compact ? 0.6 : 0.74))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 20)
                .padding(.top, 3)
            }

            actions()
                .padding(.top, compact ? 17 : (metadataText.isEmpty ? 15 : 16))
        }
        .frame(maxWidth: .infinity)
        // The navigation bar already includes extra space below its controls.
        .padding(.top, compact ? 14 : (metadataText.isEmpty ? 13 : 20))
        .padding(.bottom, compact ? 13 : (metadataText.isEmpty ? 23 : 15))
    }
}

private struct ToplistDetailHero: View {
    let playlist: Playlist
    let summary: Playlist?
    let artworkURL: URL?
    let palette: ArtworkDetailPalette
    let isPreparingPlayback: Bool
    let onPlayAll: (Bool) async -> Void

    @Environment(LibraryStore.self) private var library
    @Environment(\.musicCollectionDetailMetrics) private var detailMetrics

    @ViewBuilder
    var body: some View {
        if detailMetrics.usesAdaptiveHeader {
            AdaptiveMusicCollectionHero(
                artworkURL: artworkURL,
                title: playlist.name,
                subtitle: creatorName,
                metadataText: [updateText, L10n.format("ui.common.song_count", playlist.trackCount)].compactMap { $0 }.joined(separator: " · "),
                descriptionText: descriptionText,
                tracks: playlist.tracks,
                sourceID: playlist.id,
                isSaved: library.contains(playlist: playlist),
                isPreparingPlayback: isPreparingPlayback,
                onToggleSaved: { library.toggle(playlist: playlist) },
                onPlayAll: onPlayAll
            )
        } else {
            standardHero
        }
    }

    private var standardHero: some View {
        VStack(spacing: 0) {
            ArtworkImage(url: artworkURL, cornerRadius: 0)
                .containerRelativeFrame(.horizontal)
                .overlay(alignment: .bottom) {
                    LinearGradient(
                        colors: [
                            .clear,
                            palette.backgroundColor.opacity(0.34),
                            palette.backgroundColor,
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 126)
                }

            Text(playlist.name)
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 24)
                .padding(.top, 17)

            Text(creatorName)
                .font(.title3)
                .lineLimit(1)
                .padding(.top, 6)

            if let updateText {
                Text(updateText)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
            }

            MusicCollectionPrimaryActions(
                tracks: playlist.tracks,
                sourceID: playlist.id,
                isSaved: library.contains(playlist: playlist),
                isPreparingPlayback: isPreparingPlayback,
                onToggleSaved: {
                    library.toggle(playlist: playlist)
                },
                onPlayAll: onPlayAll
            )
                .padding(.top, 17)

            if let descriptionText {
                ExpandablePlaylistDescription(description: descriptionText)
                    .padding(.top, 27)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 20)
    }

    private var creatorName: String {
        playlist.creator?.nickname
            ?? summary?.creator?.nickname
            ?? L10n.string("ui.service.netease_cloud_music")
    }

    private var updateText: String? {
        playlist.updateFrequency?.nonempty
            ?? summary?.updateFrequency?.nonempty
    }

    private var descriptionText: String? {
        playlist.nonemptyDescription
            ?? summary?.nonemptyDescription
            ?? playlist.copywriter?.nonempty
            ?? summary?.copywriter?.nonempty
    }
}

struct MusicCollectionPrimaryActions: View {
    let tracks: [Song]
    let sourceID: Int
    let isSaved: Bool
    let isPreparingPlayback: Bool
    let onToggleSaved: () -> Void
    let onPlayAll: ((Bool) async -> Void)?
    var downloadAction: MusicCollectionDownloadAction?

    @Environment(PlayerStore.self) private var player

    var body: some View {
        MusicCollectionActionBar(
            isPreparingPlayback: isPreparingPlayback,
            isEmpty: tracks.isEmpty,
            play: { shuffled in
                Task {
                    if let onPlayAll {
                        await onPlayAll(shuffled)
                    } else {
                        await player.playAll(tracks, sourceID: sourceID, shuffled: shuffled)
                    }
                }
            }
        ) {
            if let downloadAction {
                downloadAction
            } else {
                Button(action: onToggleSaved) {
                    Image(
                        systemName: isSaved ? "checkmark" : "plus"
                    )
                    .font(.title2.weight(.semibold))
                    .frame(width: 30, height: 30)
                }
                .accessibilityLabel(
                    isSaved
                        ? L10n.string("ui.common.unfavorite")
                        : L10n.string("ui.common.favorite")
                )
            }
        }
    }
}

struct MusicCollectionActionBar<Trailing: View>: View {
    let isPreparingPlayback: Bool
    let isEmpty: Bool
    let play: (Bool) -> Void
    @ViewBuilder let trailing: () -> Trailing

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.musicCollectionDetailMetrics) private var detailMetrics

    @Environment(\.musicCollectionButtonInk) private var buttonInk
    @Environment(\.musicCollectionPalette) private var colors

    var body: some View {
        if detailMetrics.usesAdaptiveHeader {
            tabletControls
        } else {
            HStack(spacing: 14) {
                Button { play(true) } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 21, weight: .semibold))
                        .frame(width: 48, height: 48)
                        .contentShape(.circle)
                }
                .foregroundStyle(colors?.iconColor ?? Color.primary)
                .background(Color.primary.opacity(0.11), in: .circle)
                .accessibilityLabel("ui.player.shuffle")
                .disabled(isEmpty || isPreparingPlayback)

                Button { play(false) } label: {
                    HStack(spacing: 6) {
                        if isPreparingPlayback {
                            ProgressView().controlSize(.small).tint(buttonInk ?? primaryActionForeground)
                        } else {
                            Image(systemName: "play.fill")
                        }
                        Text("ui.common.play").lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .font(.body.weight(.heavy))
                    .frame(maxWidth: 160, minHeight: 48)
                    .foregroundStyle(buttonInk ?? primaryActionForeground)
                    .background(primaryActionBackground, in: .capsule)
                    .contentShape(.capsule)
                }
                .disabled(isEmpty || isPreparingPlayback)
                .accessibilityIdentifier("collection-play-all")

                trailing()
                    .frame(width: 48, height: 48)
                    .foregroundStyle(colors?.iconColor ?? Color.primary)
                    .background(Color.primary.opacity(0.11), in: .circle)
            }
            .padding(.horizontal, 14)
            .buttonStyle(.plain)
        }
    }

    private var tabletControls: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    play(true)
                } label: {
                    Image(systemName: "shuffle")
                        .font(.title2.weight(.semibold))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.regular)
                .disabled(isEmpty || isPreparingPlayback)
                .accessibilityLabel("ui.player.shuffle")

                Button {
                    play(false)
                } label: {
                    Group {
                        if isPreparingPlayback {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("ui.downloads.preparing")
                            }
                        } else {
                            Label("ui.common.play", systemImage: "play.fill")
                        }
                    }
                    .font(.body.weight(.semibold))
                    .frame(minWidth: 76, minHeight: 30)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.regular)
                .tint(primaryActionBackground)
                .foregroundStyle(primaryActionForeground)
                .disabled(isEmpty || isPreparingPlayback)

                trailing()
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.regular)
            }
        }
    }

    private var primaryActionBackground: Color {
        if detailMetrics.usesAdaptiveHeader { return .accentColor }
        return colorScheme == .dark ? .white : .black
    }

    private var primaryActionForeground: Color {
        if detailMetrics.usesAdaptiveHeader { return .white }
        return colorScheme == .dark ? .black : .white
    }
}

struct ExpandablePlaylistDescription: View {
    @Environment(\.musicCollectionPalette) private var colors
    let description: String
    var horizontalPadding: CGFloat = 20
    var previewLines = 3

    @State private var isExpanded = false
    @ScaledMetric(relativeTo: .subheadline) private var previewLineHeight = 20.0

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                isExpanded.toggle()
            }
        } label: {
            if previewLines == 2 && !isExpanded {
                // Keep More visible when an album note extends beyond the second line.
                Text(description)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(colors?.secondaryColor ?? Color.primary.opacity(0.74))
                    .multilineTextAlignment(.leading)
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .mask(alignment: .bottomTrailing) {
                        Color.black.overlay(alignment: .bottomTrailing) {
                            LinearGradient(colors: [.clear, .black, .black],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: previewLineHeight * 4, height: previewLineHeight)
                                .blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Text("ui.common.more").font(.footnote.weight(.heavy))
                    }
            } else {
                Text(
                    "\(description)  \(Text(isExpanded ? L10n.string("ui.common.collapse") : L10n.string("ui.common.more")).bold())"
                )
                .font(.body)
                .foregroundStyle(colors?.secondaryColor ?? Color.secondary)
                .multilineTextAlignment(.leading)
                .lineLimit(isExpanded ? nil : previewLines)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, horizontalPadding)
        .accessibilityLabel(
            isExpanded
                ? L10n.string("ui.playlists.collapse_description")
                : L10n.string("ui.playlists.expand_description")
        )
    }
}

struct MusicCollectionArtworkBackdrop: View {
    let blurredArtworkImage: CGImage?
    let palette: ArtworkDetailPalette

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                palette.backgroundColor

                if let blurredArtworkImage {
                    Image(decorative: blurredArtworkImage, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .opacity(0.22)
                        .transition(.opacity)
                }

                LinearGradient(
                    colors: backdropOverlayColors,
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var backdropOverlayColors: [Color] {
        if palette.prefersDarkAppearance {
            return [
                .black.opacity(0.08),
                .black.opacity(0.24),
                .black.opacity(0.40),
            ]
        }
        return [
            .white.opacity(0.06),
            .white.opacity(0.16),
            .white.opacity(0.30),
        ]
    }
}

private extension Playlist {
    var nonemptyDescription: String? {
        playlistDescription?.nonempty
    }
}

private extension String {
    var nonempty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

private extension Int {
    var compactPlayCount: String {
        formatted(
            .number
                .notation(.compactName)
                .locale(L10n.locale)
        )
    }
}
