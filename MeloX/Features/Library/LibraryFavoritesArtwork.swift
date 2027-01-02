import Nuke
import SwiftUI
import UIKit

/// Only the visible library page is inspected. Never load more tracks to build a cover.
struct FavoritesCoverSource: Equatable {
    let style: FavoritesCoverStyle
    let photo: URL?
    let playlist: URL?
    let albums: [URL]

    init(style: FavoritesCoverStyle, photo: URL?, playlist: URL?, songs: [Song]) {
        self.style = style
        self.photo = style == .photo ? photo : nil
        self.playlist = playlist
        var result: [URL] = []
        var ids: Set<Int> = []
        for song in songs {
            guard let album = song.album, let url = album.artworkURL(dimension: 768),
                  !result.contains(url), album.id <= 0 || ids.insert(album.id).inserted else { continue }
            result.append(url)
            if style != .collage || result.count == 4 { break }
        }
        albums = result
    }

    func image() async -> UIImage? {
        if let photo {
            let data = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: photo) }.value
            if let data, let image = UIImage(data: data) { return image }
        }
        if style == .playlist, let playlist, let image = await load(playlist) {
            return image
        }
        if style == .collage, albums.count == 4 {
            // Nuke starts all requests immediately. Awaiting the handles in
            // order keeps the album positions stable without nested async lets.
            let requests = albums.map { ImagePipeline.shared.imageTask(with: $0) }
            defer {
                if Task.isCancelled { requests.forEach { $0.cancel() } }
            }
            var tiles: [UIImage] = []
            for request in requests {
                guard !Task.isCancelled else { return nil }
                if let tile = try? await request.image { tiles.append(tile) }
            }
            guard !Task.isCancelled else { return nil }
            if tiles.count == 4 { return mosaic(tiles) }
            if let first = tiles.first { return first }
        } else if let first = albums.first, let image = await load(first) {
            return image
        }
        if style != .playlist, let playlist { return await load(playlist) }
        return nil
    }

    private func load(_ url: URL) async -> UIImage? {
        guard !Task.isCancelled else { return nil }
        return try? await ImagePipeline.shared.image(for: ImageRequest(url: url))
    }

    private func mosaic(_ tiles: [UIImage]) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let side: CGFloat = 360
        let size = CGSize(width: side * 2, height: side * 2)
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            for (index, image) in tiles.enumerated() {
                let cell = CGRect(x: CGFloat(index % 2) * side, y: CGFloat(index / 2) * side,
                                  width: side, height: side)
                let scale = side / max(1, min(image.size.width, image.size.height))
                let w = image.size.width * scale
                let h = image.size.height * scale
                renderer.cgContext.saveGState()
                renderer.cgContext.clip(to: cell)
                image.draw(in: CGRect(x: cell.midX - w / 2, y: cell.midY - h / 2, width: w, height: h))
                renderer.cgContext.restoreGState()
            }
        }
    }
}

struct LibraryFavoritesArtwork: View {
    var cornerRadius: CGFloat = 12
    var onBackdropChange: ((ArtworkDetailAssets?) -> Void)? = nil

    @Environment(LibraryStore.self) private var library
    @Environment(AppSettings.self) private var settings
    private struct Cover {
        let source: FavoritesCoverSource
        let image: UIImage
        var backdropReady = false
    }

    @State private var cover: Cover?

    var body: some View {
        let preferences = settings.favoritesCover
        let source = FavoritesCoverSource(
            style: preferences.style, photo: preferences.photoURL,
            playlist: library.likedPlaylistArtworkURL, songs: library.favoriteSongs
        )
        Color.secondary.opacity(0.12)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let cover, cover.source == source {
                    Image(uiImage: cover.image).resizable().scaledToFill()
                } else {
                    Image(systemName: "music.note")
                        .resizable().scaledToFit()
                        .foregroundStyle(.secondary)
                        .scaleEffect(0.42)
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
            .accessibilityHidden(true)
            .libraryLoad(id: source) { source in
                Task { @MainActor in
                    guard !Task.isCancelled else { return }
                    if cover?.source != source {
                        let loaded = await source.image()
                        guard !Task.isCancelled else { return }
                        // Display the decoded cover before sampling the background.
                        cover = loaded.map { Cover(source: source, image: $0) }
                    }
                    guard let onBackdropChange, cover?.backdropReady != true else { return }
                    guard let cgImage = cover?.image.cgImage else {
                        onBackdropChange(nil)
                        return
                    }
                    let assets = await ArtworkAccentColorProvider.shared.backdropAssets(forImage: cgImage)
                    guard !Task.isCancelled, cover?.source == source else { return }
                    cover?.backdropReady = true
                    onBackdropChange(assets)
                }
            }
    }
}
