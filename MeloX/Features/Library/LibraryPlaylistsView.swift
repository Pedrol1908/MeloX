import SwiftUI

struct FavoritePlaylistRoute: Hashable {}

struct LibraryPlaylistsView: View {
    let searchQuery: String

    @Environment(NeteaseAPI.self) private var api
    @Environment(LibraryStore.self) private var library

    @Namespace private var covers
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsCreation = false
    @State private var showsOrder = false
    @State private var pendingDeletion: Playlist?
    @State private var isDeletingPlaylist = false
    @State private var deletionError: String?

    var body: some View {
        List {
            if !isSearching, let userID = library.profile?.id {
                NavigationLink {
                    UserListeningRankView(userID: userID)
                } label: {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(LinearGradient(colors: [.orange, .red, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 64, height: 64)
                            .overlay { Image(systemName: "chart.bar.fill").font(.title).foregroundStyle(.white) }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("ui.library.my_listening_rank").font(.body.weight(.medium))
                            Text("ui.shelf.rank.hint").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityHint("ui.library.my_listening_rank.hint")
            }

            if showsFavorites {
                NavigationLink(value: FavoritePlaylistRoute()) {
                    HStack(spacing: 12) {
                        LibraryFavoritesArtwork(cornerRadius: 6)
                            .frame(width: 64, height: 64)
                            .matchedTransitionSource(id: "favorites", in: covers)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(AppTab.librarySongs.title).font(.body.weight(.medium))
                            Text(L10n.format("ui.common.song_count", library.favoriteSongTotalCount))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section {
                ForEach(displayedPlaylists) { playlist in
                    NavigationLink(value: MusicRoute.playlist(playlist)) {
                        LibraryPlaylistRow(playlist: playlist)
                    }
                    .swipeActions(edge: .trailing) {
                        if library.canDelete(playlist) {
                            Button(role: .destructive) { pendingDeletion = playlist } label: {
                                Label("ui.playlists.delete.action", systemImage: "trash")
                            }
                        } else if library.canUnsubscribe(playlist) {
                            Button(role: .destructive) {
                                library.toggle(playlist: playlist)
                            } label: {
                                Label(
                                    L10n.string("ui.common.unfavorite"),
                                    systemImage: "heart.slash"
                                )
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationDestination(for: FavoritePlaylistRoute.self) { _ in
            if reduceMotion {
                LibraryView(fixedPage: .songs)
            } else {
                LibraryView(fixedPage: .songs)
                    .navigationTransition(.zoom(sourceID: "favorites", in: covers))
            }
        }
        .disabled(isDeletingPlaylist)
        .confirmationDialog(
            "ui.playlists.delete.title",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { playlist in
            Button("ui.playlists.delete.action", role: .destructive) {
                Task { await deletePlaylist(playlist) }
            }
            Button("ui.common.cancel", role: .cancel) {}
        } message: { playlist in
            Text(L10n.format("ui.playlists.delete.message", playlist.name))
        }
        .alert("ui.library.error.title", isPresented: Binding(
            get: { deletionError != nil },
            set: { if !$0 { deletionError = nil } }
        )) {
            Button("ui.common.ok", role: .cancel) { deletionError = nil }
        } message: {
            Text(deletionError ?? "")
        }

        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if library.favoritePlaylists.count > 1, !isSearching {
                    Button("ui.playlists.order.library", systemImage: "arrow.up.arrow.down") { showsOrder = true }
                }
                Button("ui.playlists.create.title", systemImage: "plus") { showsCreation = true }
                    .disabled(!library.isLoggedIn)
            }
        }
        .sheet(isPresented: $showsOrder) {
            LibraryPlaylistOrderView(api: api, library: library)
        }
        .sheet(isPresented: $showsCreation) {
            PlaylistCreationSheet { name, isPrivate in
                try await library.createPlaylist(name: name, isPrivate: isPrivate)
            }
            .presentationDetents([.medium])
        }
        .refreshable {
            await library.refresh(force: true)
        }
        .overlay {
            if isSearching, displayedPlaylists.isEmpty, !showsFavorites {
                ContentUnavailableView.search(text: normalizedSearchQuery)
                    .allowsHitTesting(false)
            }
        }
    }

    private func deletePlaylist(_ playlist: Playlist) async {
        isDeletingPlaylist = true
        defer { isDeletingPlaylist = false }
        do {
            try await library.deletePlaylist(playlist)
        } catch {
            deletionError = error.localizedDescription
        }
    }

    private var normalizedSearchQuery: String {
        normalizedLibrarySearchQuery(searchQuery)
    }

    private var isSearching: Bool {
        !normalizedSearchQuery.isEmpty
    }

    private var showsFavorites: Bool {
        !isSearching || AppTab.librarySongs.title.localizedCaseInsensitiveContains(normalizedSearchQuery)
    }

    private var displayedPlaylists: [Playlist] {
        filterLibraryPlaylists(
            library.favoritePlaylists,
            query: normalizedSearchQuery
        )
    }
}

private struct LibraryPlaylistRow: View {
    let playlist: Playlist

    var body: some View {
        HStack(spacing: 12) {
            ArtworkImage(url: playlist.artworkURL, cornerRadius: 6)
                .frame(width: 64, height: 64)
                .musicMatchedTransitionSource(for: .playlist(playlist))
            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(playlist.subscribed ? (playlist.creator?.nickname ?? L10n.format("ui.common.song_count", playlist.trackCount)) : L10n.format("ui.common.song_count", playlist.trackCount))
                    .lineLimit(1)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
