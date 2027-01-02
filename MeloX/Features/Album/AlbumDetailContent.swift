import SwiftUI

struct AlbumDetailContent: View {
    let album: Album
    let songs: [Song]
    let palette: ArtworkDetailPalette
    let blurredBackdropImage: CGImage?
    let searchQuery: String
    let isLoading: Bool
    let failureMessage: String?
    let isSubscribed: Bool
    let downloadCoordinator: MusicCollectionDownloadCoordinator?
    let onToggleSubscription: () -> Void
    let onRetry: () -> Void
    let onRefresh: () async -> Void
    var highlightedSongID: Int?
    var downloadAction: MusicCollectionDownloadAction?

    var body: some View {
        MusicCollectionDetailLayoutView(
            palette: palette,
            blurredBackdropImage: blurredBackdropImage,
            onRefresh: onRefresh
        ) {
            StandardMusicCollectionDetailHero(
                artworkURL: album.artworkURL,
                title: album.markedName,
                subtitle: album.artistText,
                metadataText: metadataText,
                descriptionText: album.albumDescription?.nonemptyAlbumMetadata,
                tracks: songs,
                sourceID: album.id,
                isSaved: isSubscribed,
                onToggleSaved: onToggleSubscription,
                downloadAction: downloadAction,
                isAlbum: true,
                quality: albumQuality
            )

        } tracks: {
            MusicCollectionTrackContent(
                tracks: songs,
                searchQuery: searchQuery,
                sourceID: album.id,
                albumArtworkURL: album.artworkURL(dimension: 160),
                isAlbum: true,
                loadingTitle: L10n.string("ui.album.loading"),
                isLoading: isLoading,
                failureMessage: failureMessage,
                downloadSelection: downloadCoordinator,
                onRetry: onRetry,
                highlightedSongID: highlightedSongID
            )
            if !songs.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    if let date = releaseDate {
                        Text(date, format: .dateTime.year().month().day())
                    }
                    Text(L10n.format("ui.common.song_count", songs.count))
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(palette.collection?.secondaryColor ?? Color.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
        }
        .foregroundStyle(.primary)
    }

    private var releaseDate: Date? {
        guard let time = album.publishTime, time > 0 else { return nil }
        return Date(timeIntervalSince1970: time / 1_000)
    }

    private var albumQuality: MusicQuality? {
        guard !songs.isEmpty, songs.count >= (album.size ?? 0) else { return nil }
        if songs.allSatisfy({ $0.audioAvailability.hiResolution != nil }) { return .hiResolution }
        if songs.allSatisfy({ $0.audioAvailability.lossless != nil || $0.audioAvailability.hiResolution != nil }) {
            return .lossless
        }
        return nil
    }

    private var metadataText: String {
        var components = [album.genre?.nonemptyAlbumMetadata
                          ?? album.type?.nonemptyAlbumMetadata ?? L10n.string("ui.common.album")]
        if let releaseDate {
            // Formatting the year as a number inserts a thousands separator.
            components.append(releaseDate.formatted(.dateTime.year().locale(L10n.locale)))
        }
        return L10n.joined(
            components,
            separatorKey: "ui.common.metadata_separator"
        )
    }
}

private extension String {
    var nonemptyAlbumMetadata: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
