import SwiftUI

struct LibrarySongsView: View {
    @Binding var searchQuery: String
    @State private var hasRevealedSearch = false
    @State private var isSearchPresented = false

    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppSettings.self) private var settings
    @Environment(\.colorScheme) private var systemColorScheme

    @State private var coverAssets: ArtworkDetailAssets?
    @State private var showsCoverSettings = false
    @State private var searchReloadToken = 0
    @State private var searchPreparationID: UUID?
    @State private var isStartingHeartMode = false
    @State private var heartModeErrorMessage: String?
    // A row tap replaces the queue too, but never starts a header action.
    @State private var playbackRequest: (id: UUID, fromHeader: Bool)?
    private var isPreparingPlayback: Bool { playbackRequest?.fromHeader == true }
    @State private var playbackErrorMessage: String?
    @State private var trackWindow = PlaylistTrackWindow()
    @State private var trackLocator = MusicCollectionTrackLocator()
    @State private var songToLocate: Int?
    @State private var locateErrorMessage: String?

    var body: some View {
        let songs = displayedSongs
        let showsArtwork = settings.showsCollectionTrackArtwork
        ScrollViewReader { proxy in
            List {
                if !songs.isEmpty {
                    if isSearching {
                        searchPlaybackButtons
                            .listRowBackground(Color.clear)
                    } else {
                        favoritesHeader
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                }

                ForEach(songs.enumerated(), id: \.element.id) { index, song in
                    PlaylistTrackRow(
                        window: trackWindow,
                        position: index,
                        song: song,
                        tracks: songs,
                        sourceID: library.likedPlaylistID,
                        index: index,
                        showsArtwork: showsArtwork,
                        albumArtworkURL: nil,
                        downloadSelection: nil,
                        onPlaySong: { playDisplayedSongs(startingAt: $0) },
                        onRemoveSong: nil,
                        isHighlighted: trackLocator.highlightedSongID == song.id
                    )
                    .id(song.id)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in
                        showsArtwork ? 80 : 52
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            library.toggle(song: song)
                        } label: {
                            Label("ui.common.unfavorite", systemImage: "heart.slash")
                        }
                    }
                }

                paginationFooter
                    .listRowBackground(Color.clear)
            }
            .modifier(PlaylistTrackUpdates(window: trackWindow, tracks: songs,
                                           showsArtwork: showsArtwork, fallback: nil))
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .libraryLoad(id: songToLocate) { songID in
                Task { @MainActor in
                    guard !Task.isCancelled else { return }
                    await locateSong(songID)
                }
            }
            .libraryLoad(id: trackLocator.request) { _ in
                Task { @MainActor in
                    guard !Task.isCancelled else { return }
                    await trackLocator.scroll(using: proxy, reduceMotion: reduceMotion)
                }
            }
        }
        .listStyle(.plain)
        .modifier(FavoritesSearchDrawer(
            query: $searchQuery,
            revealed: $hasRevealedSearch,
            isPresented: $isSearchPresented
        ))
        .background { artworkBackground }
        .foregroundStyle(.primary)
        .environment(\.colorScheme, palette.colorScheme)
        .toolbarColorScheme(palette.colorScheme, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if songToLocate != nil {
                    ProgressView()
                        .accessibilityLabel("ui.collection.locating_playing")
                }
                if let id = library.likedPlaylistID,
                   let url = URL(string: "https://music.163.com/playlist?id=\(id)") {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("ui.common.share")
                }
                Menu {
                    Button("ui.library.search.favorite_songs", systemImage: "magnifyingglass") {
                        hasRevealedSearch = true
                        isSearchPresented = true
                    }
                    Button("ui.favorites.cover.title", systemImage: "photo.on.rectangle") {
                        showsCoverSettings = true
                    }
                    Button("ui.collection.locate_playing", systemImage: "scope") {
                        songToLocate = currentSongID
                    }
                    .disabled(currentSongID == nil || songToLocate != nil || isPreparingSearchResults)
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("ui.common.more")
            }
        }
        .sheet(isPresented: $showsCoverSettings) {
            NavigationStack {
                FavoritesCoverSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("ui.common.done") { showsCoverSettings = false }
                        }
                    }
            }
        }
        .alert("ui.collection.locate_failed", isPresented: Binding(
            get: { locateErrorMessage != nil },
            set: { if !$0 { locateErrorMessage = nil } }
        )) {
            Button("ui.common.ok", role: .cancel) { locateErrorMessage = nil }
        } message: {
            Text(locateErrorMessage ?? "")
        }
        .refreshable {
            songToLocate = nil
            trackLocator.reset()
            await library.refresh(force: true)
            if isSearching {
                await prepareSearchResults(debounced: false)
            }
        }
        .overlay {
            emptyState.allowsHitTesting(false)
        }
        .libraryLoad(id: searchRequest) { _ in
            Task { @MainActor in
                guard !Task.isCancelled else { return }
                await prepareSearchResults(debounced: true)
            }
        }
        .alert(
            "ui.library.heart_mode_failed",
            isPresented: Binding(
                get: { heartModeErrorMessage != nil },
                set: { presented in
                    if !presented {
                        heartModeErrorMessage = nil
                    }
                }
            )
        ) {
            Button("ui.common.ok", role: .cancel) {
                heartModeErrorMessage = nil
            }
        } message: {
            Text(heartModeErrorMessage ?? L10n.string("ui.error.try_again_later"))
        }
        .alert(
            "ui.library.play_all_failed",
            isPresented: Binding(
                get: { playbackErrorMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        playbackErrorMessage = nil
                    }
                }
            )
        ) {
            Button("ui.common.ok", role: .cancel) {
                playbackErrorMessage = nil
            }
        } message: {
            Text(playbackErrorMessage ?? L10n.string("ui.library.complete_song_list_failed"))
        }
    }

    private var normalizedSearchQuery: String {
        normalizedLibrarySearchQuery(searchQuery)
    }

    private var currentSongID: Int? {
        guard let song = player.currentSong, library.contains(song: song),
              !filterMusicCollectionTracks([song], query: normalizedSearchQuery).isEmpty else {
            return nil
        }
        return song.id
    }

    private func locateSong(_ songID: Int) async {
        defer { songToLocate = nil }
        locateErrorMessage = nil
        let isLoaded = await library.loadFavoriteSongForLocation(songID)
        guard !Task.isCancelled else { return }
        guard isLoaded else {
            locateErrorMessage = library.favoriteSongsLoadMoreError
                ?? L10n.string("ui.collection.locate_unavailable")
            return
        }
        guard displayedSongs.contains(where: { $0.id == songID }) else { return }
        trackLocator.locate(songID)
    }

    private var isSearching: Bool {
        !normalizedSearchQuery.isEmpty
    }

    private var searchRequest: LibrarySongSearchRequest? {
        guard isSearching else { return nil }
        return LibrarySongSearchRequest(query: normalizedSearchQuery, reloadToken: searchReloadToken)
    }

    private var isPreparingSearchResults: Bool {
        isSearching && searchPreparationID != nil
    }

    private var displayedSongs: [Song] {
        filterMusicCollectionTracks(
            library.favoriteSongs,
            query: normalizedSearchQuery
        )
    }

    private var palette: ArtworkDetailPalette {
        coverAssets?.palette ?? .fallback(prefersDarkAppearance: systemColorScheme == .dark)
    }

    private var artworkBackground: some View {
        MusicCollectionArtworkBackdrop(
            blurredArtworkImage: coverAssets?.blurredBackdropImage,
            palette: palette
        )
        // Keep cover contrast local to the header. The shared tab bar uses the app tint.
        .overlay {
            if settings.favoritesCover.style == .latest, let accent = coverAssets?.palette.accentRGB {
                LinearGradient(
                    colors: [Color(red: accent.x, green: accent.y, blue: accent.z).opacity(0.34), .clear],
                    startPoint: .top, endPoint: .bottom
                )
                .ignoresSafeArea()
            }
        }
        .overlay {
            let base = palette.prefersDarkAppearance ? Color.black : Color.white
            LinearGradient(stops: [
                .init(color: .clear, location: 0.22),
                .init(color: base.opacity(0.60), location: 0.63),
                .init(color: base.opacity(0.95), location: 0.88)
            ], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }

    private var favoritesHeader: some View {
        MusicCollectionPhoneHeader(
            compact: true,
            title: AppTab.librarySongs.title,
            subtitle: library.profile?.nickname ?? L10n.string("ui.service.netease_cloud_music"),
            metadataText: L10n.joined(
                [L10n.string("ui.common.playlist"), L10n.format("ui.common.song_count", library.favoriteSongTotalCount)],
                separatorKey: "ui.common.metadata_separator"
            )
        ) {
            LibraryFavoritesArtwork(onBackdropChange: { assets in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    coverAssets = assets
                }
            })
        } actions: {
            MusicCollectionActionBar(
                isPreparingPlayback: isPreparingPlayback,
                isEmpty: false,
                play: { playDisplayedSongs(shuffled: $0) }
            ) {
                Button(action: startHeartMode) {
                    Group {
                        if isStartingHeartMode {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "heart.fill")
                                .font(.title2.weight(.semibold))
                        }
                    }
                    .frame(width: 30, height: 30)
                }
                .accessibilityLabel("ui.home.action.heart_mode")
                .disabled(!library.canStartHeartMode || isStartingHeartMode)
            }
        }
    }

    @ViewBuilder
    private var searchPlaybackButtons: some View {
        Button(action: { playDisplayedSongs() }) {
            HStack {
                Label("ui.common.play_search_results", systemImage: "play.fill")
                Spacer()
                if isPreparingPlayback { ProgressView().controlSize(.small) }
            }
        }
        .disabled(isPreparingPlayback)

        Button("ui.player.shuffle", systemImage: "shuffle") {
            playDisplayedSongs(shuffled: true)
        }
        .disabled(isPreparingPlayback || isPreparingSearchResults)
    }

    @ViewBuilder
    private var paginationFooter: some View {
        if isSearching {
            if isPreparingSearchResults {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("ui.library.searching_all_favorite_songs")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .listRowSeparator(.hidden)
            } else if let failureMessage = library.favoriteSongsLoadMoreError,
                      library.hasMoreFavoriteSongs {
                VStack(spacing: 8) {
                    Text(failureMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button("ui.library.search_again") {
                        searchReloadToken += 1
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .listRowSeparator(.hidden)
            }
        } else if library.hasMoreFavoriteSongs {
            MusicCollectionPaginationFooter(
                isLoading: library.isLoadingMoreFavoriteSongs,
                failureMessage: library.favoriteSongsLoadMoreError,
                loadToken: library.favoriteSongsNextOffset,
                action: {
                    await library.loadMoreFavoriteSongs()
                }
            )
            .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if displayedSongs.isEmpty,
           !isPreparingSearchResults,
           !hasSearchLoadFailure {
            if isSearching {
                ContentUnavailableView.search(text: normalizedSearchQuery)
            } else if !library.hasMoreFavoriteSongs {
                ContentUnavailableView {
                    VStack(spacing: 14) {
                        LibraryFavoritesArtwork().frame(width: 140, height: 140)
                        Text("ui.library.no_favorite_songs")
                    }
                } description: {
                    Text("ui.library.no_favorite_songs.message")
                }
            }
        }
    }

    private var hasSearchLoadFailure: Bool {
        isSearching
            && library.favoriteSongsLoadMoreError != nil
            && library.hasMoreFavoriteSongs
    }

    private func prepareSearchResults(debounced: Bool) async {
        guard isSearching else {
            searchPreparationID = nil
            return
        }

        guard library.hasMoreFavoriteSongs else { return }

        let preparationID = UUID()
        searchPreparationID = preparationID
        defer {
            if searchPreparationID == preparationID {
                searchPreparationID = nil
            }
        }

        if debounced {
            do {
                try await Task.sleep(for: .milliseconds(300))
            } catch {
                return
            }
        }

        guard !Task.isCancelled else { return }
        await library.loadRemainingFavoriteSongs()
    }

    private func startHeartMode() {
        guard !isStartingHeartMode,
              let playlistID = library.likedPlaylistID,
              let seedSongID = library.randomHeartModeSeedSongID() else {
            return
        }

        isStartingHeartMode = true
        heartModeErrorMessage = nil
        Task { @MainActor in
            defer { isStartingHeartMode = false }
            do {
                try await player.playHeartMode(
                    playlistID: playlistID,
                    seedSongID: seedSongID
                )
            } catch is CancellationError {
                return
            } catch {
                heartModeErrorMessage = error.localizedDescription
            }
        }
    }

    private func playDisplayedSongs(startingAt song: Song? = nil, shuffled: Bool = false) {
        let request = UUID()
        playbackRequest = (request, song == nil)
        playbackErrorMessage = nil

        Task { @MainActor in
            guard request == playbackRequest?.id else { return }
            defer { if request == playbackRequest?.id { playbackRequest = nil } }
            do {
                try await player.playCollection(
                    ids: isSearching ? [] : library.favoriteSongIDs,
                    displayed: displayedSongs,
                    startingAt: song,
                    sourceID: library.likedPlaylistID,
                    shuffled: shuffled
                )
            } catch is CancellationError {
                return
            } catch {
                if request == playbackRequest?.id { playbackErrorMessage = error.localizedDescription }
            }
        }
    }
}

// iOS opens an automatic navigation drawer on a newly mounted tab root.
// Wait for the first pull or return to the top, then leave scrolling to the system.
private struct FavoritesSearchDrawer: ViewModifier {
    @Binding var query: String
    @Binding var revealed: Bool
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        if revealed || !query.isEmpty {
            content
                .searchable(
                    text: $query,
                    isPresented: $isPresented,
                    placement: .navigationBarDrawer(displayMode: .automatic),
                    prompt: Text("ui.library.search.favorite_songs")
                )
                .autocorrectionDisabled()
        } else {
            content
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top < -24
                } action: { _, pulled in
                    if pulled { revealed = true }
                }
                .onScrollPhaseChange { oldPhase, phase, context in
                    guard phase == .idle, oldPhase == .interacting || oldPhase == .decelerating else { return }
                    let geometry = context.geometry
                    if geometry.contentOffset.y + geometry.contentInsets.top <= 1 {
                        revealed = true
                    }
                }
        }
    }
}

private struct LibrarySongSearchRequest: Hashable {
    let query: String
    let reloadToken: Int
}
