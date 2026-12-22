import SwiftUI

struct LibraryAlbumsView: View {
    let searchQuery: String

    @Environment(LibraryStore.self) private var library

    var body: some View {
        let query = normalizedLibrarySearchQuery(searchQuery)
        let albums = library.favoriteAlbums.filter { album in
            query.isEmpty
                || album.name.localizedCaseInsensitiveContains(query)
                || album.artistText.localizedCaseInsensitiveContains(query)
        }

        ScrollView {
            LibraryAlbumGrid(albums: albums)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .refreshable {
            await library.refresh(force: true)
        }
        .overlay {
            if library.favoriteAlbums.isEmpty, library.phase == .loading {
                ProgressView("ui.library.loading")
            } else if albums.isEmpty {
                if !query.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    ContentUnavailableView(
                        "ui.library.no_favorite_albums",
                        systemImage: "square.stack",
                        description: Text("ui.library.no_favorite_albums.message")
                    )
                }
            }
        }
    }
}

struct LibraryAlbumGrid: View {
    let albums: [Album]

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var columns: [GridItem] {
        let count = typeSize.isAccessibilitySize ? 2 : (sizeClass == .regular ? 5 : 3)
        return Array(repeating: GridItem(.flexible(minimum: 0), spacing: 12, alignment: .top), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 20) {
            ForEach(albums) { album in
                let route = MusicRoute.album(album)
                NavigationLink(value: route) {
                    VStack(spacing: 5) {
                        ArtworkImage(url: album.artworkURL(dimension: 420), cornerRadius: 8)
                            .overlay {
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                            }
                            .shadow(color: .black.opacity(0.12), radius: 5, y: 3)
                        album.markedTitle
                            .font(.footnote.weight(.medium))
                            .multilineTextAlignment(.center)
                            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: album.accessibleName))
                .accessibilityValue(Text(verbatim: album.artistText))
                .musicMatchedTransitionSource(for: route)
            }
        }
    }
}
