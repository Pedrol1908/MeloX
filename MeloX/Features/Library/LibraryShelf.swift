import SwiftUI

/// Persist only stable, namespaced IDs. Artwork and titles always come from the signed-in account.
private struct LibraryItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let cover: URL?
    let route: MusicRoute?
    var timestamp: Double? = nil
    var isArtist = false

    var date: Double? {
        guard let timestamp, timestamp > 0 else { return nil }
        return timestamp > 10_000_000_000 ? timestamp / 1_000 : timestamp
    }
}

struct LibraryShelf<Categories: View>: View {
    let account: Int
    @ViewBuilder let categories: () -> Categories
    @Environment(LibraryStore.self) private var library
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage private var selection: String
    @State private var editing = false
    @State private var query = ""

    init(account: Int, @ViewBuilder categories: @escaping () -> Categories) {
        self.account = account
        self.categories = categories
        _selection = AppStorage(wrappedValue: "auto", "library.pins.v1.\(account)")
    }

    private var catalog: [LibraryItem] {
        var items: [LibraryItem] = []
        if library.likedPlaylistID != nil {
            items.append(LibraryItem(id: "favorites", title: AppTab.librarySongs.title,
                subtitle: L10n.format("ui.common.song_count", library.favoriteSongTotalCount),
                cover: nil, route: nil))
        }
        for album in library.favoriteAlbums where album.id > 0 {
            items.append(LibraryItem(id: "album-\(album.id)", title: album.name, subtitle: album.artistText,
                cover: album.artworkURL(dimension: 512), route: .album(album), timestamp: album.libraryAddedAt))
        }
        for list in library.favoritePlaylists where list.id > 0 {
            let owned = list.creator?.userID == account
            items.append(LibraryItem(id: "playlist-\(list.id)", title: list.name,
                subtitle: L10n.format("ui.common.song_count", list.trackCount),
                cover: makeArtworkURL(from: list.coverURLString, dimension: 512), route: .playlist(list),
                timestamp: owned ? list.createdAt : list.libraryAddedAt))
        }
        for artist in library.favoriteArtists where artist.id > 0 {
            items.append(LibraryItem(id: "artist-\(artist.id)", title: artist.name,
                subtitle: LibraryPage.artists.title, cover: artist.artworkURL,
                route: .artist(artist.id), isArtist: true))
        }
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }
    }

    private func pinned(in items: [LibraryItem]) -> [LibraryItem] {
        if selection == "auto" {
            // Start with a mix of types and fill empty slots from the remaining collection.
            let sample = ["favorites", "artist-", "album-", "playlist-"].compactMap { prefix in
                items.first { $0.id.hasPrefix(prefix) }
            }
            let used = Set(sample.map(\.id))
            return Array((sample + Array(items.lazy.filter { !used.contains($0.id) }.prefix(6))).prefix(6))
        }
        let lookup = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var seen = Set<String>()
        return selection.split(separator: ",").map(String.init).filter { seen.insert($0).inserted }
            .compactMap { lookup[$0] }.prefix(6).map { $0 }
    }

    private func save(_ pins: [LibraryItem]) {
        selection = pins.prefix(6).map(\.id).joined(separator: ",")
    }

    var body: some View {
        let items = catalog
        let pins = pinned(in: items)
        let chosen = Set(pins.map(\.id))
        let media = items.filter { !$0.isArtist && $0.route != nil }
        let dated = media.filter { $0.date != nil }.sorted { ($0.date ?? 0) > ($1.date ?? 0) }
        VStack(alignment: .leading, spacing: 0) {
            if !pins.isEmpty {
                grid(pins)
                    .padding(.top, 8)
                    .padding(.bottom, 20)
            }
            categories()
            if !media.isEmpty {
                Text(LocalizedStringKey(dated.isEmpty ? "ui.shelf.collections" : "ui.shelf.recent"))
                    .font(.title2.bold())
                    .padding(.top, 22)
                    .padding(.bottom, 14)
                LazyVGrid(columns: columns(typeSize.isAccessibilitySize ? 1 : 2), spacing: 20) {
                    ForEach((dated.isEmpty ? media : dated).prefix(12)) { item in
                        tile(item, details: true, transition: !chosen.contains(item.id))
                            .contextMenu { pinAction(item, pins: pins) }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("ui.shelf.edit", systemImage: "pin") { editing = true }
                    .disabled(items.isEmpty)
            }
        }
        .sheet(isPresented: $editing, onDismiss: { query = "" }) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        grid(pins, editing: true)
                        Text("ui.shelf.hint").font(.footnote).foregroundStyle(.secondary)
                        Text("ui.shelf.add").font(.title2.bold())
                        LazyVStack(spacing: 12) {
                            ForEach(items.filter {
                                !chosen.contains($0.id) && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
                                    || $0.subtitle.localizedCaseInsensitiveContains(query))
                            }) { item in
                                Button {
                                    guard pins.count < 6 else { return }
                                    save(pins + [item])
                                } label: {
                                    HStack(spacing: 12) {
                                        artwork(item).frame(width: 48, height: 48)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title).font(.body.weight(.medium))
                                            Text(item.subtitle).font(.footnote).foregroundStyle(.secondary)
                                        }.lineLimit(1)
                                        Spacer()
                                        Image(systemName: "plus").foregroundStyle(.tint)
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain).disabled(pins.count >= 6)
                            }
                        }
                    }.padding(20)
                }
                .searchable(text: $query)
                .navigationTitle("ui.shelf.edit")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("ui.common.done") { editing = false }
                    }
                }
            }
        }
    }

    private func columns(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 0), spacing: 12, alignment: .top), count: count)
    }

    private func grid(_ pins: [LibraryItem], editing: Bool = false) -> some View {
        LazyVGrid(columns: columns(typeSize.isAccessibilitySize ? 2 : 3), spacing: 18) {
            ForEach(pins) { item in
                if editing {
                    tileLabel(item, details: false)
                        .draggable(item.id)
                        .dropDestination(for: String.self) { ids, _ in
                            guard let id = ids.first, let from = pins.firstIndex(where: { $0.id == id }),
                                  let to = pins.firstIndex(where: { $0.id == item.id }) else { return false }
                            move(pins, from: from, to: to)
                            return true
                        }
                        .accessibilityAdjustableAction { direction in
                            guard let from = pins.firstIndex(where: { $0.id == item.id }) else { return }
                            move(pins, from: from, to: from + (direction == .increment ? 1 : -1))
                        }
                        .overlay(alignment: .topLeading) {
                            Button {
                                save(pins.filter { $0.id != item.id })
                            } label: {
                                Image(systemName: "minus.circle.fill").font(.title2)
                                    .symbolRenderingMode(.palette).foregroundStyle(Color.primary, Color(uiColor: .systemBackground))
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("ui.shelf.unpin")
                            .offset(x: -15, y: -15)
                        }
                } else {
                    tile(item, details: false, transition: true)
                        .contextMenu { pinAction(item, pins: pins) }
                }
            }
        }
    }

    private func move(_ pins: [LibraryItem], from: Int, to: Int) {
        guard pins.indices.contains(to) else { return }
        var reordered = pins
        let item = reordered.remove(at: from)
        reordered.insert(item, at: to)
        withAnimation(reduceMotion ? nil : .snappy) { save(reordered) }
    }

    @ViewBuilder
    private func pinAction(_ item: LibraryItem, pins: [LibraryItem]) -> some View {
        if pins.contains(where: { $0.id == item.id }) {
            Button("ui.shelf.unpin", systemImage: "pin.slash") { save(pins.filter { $0.id != item.id }) }
        } else if pins.count < 6 {
            Button("ui.shelf.add", systemImage: "pin") { save(pins + [item]) }
        }
        Button("ui.shelf.edit", systemImage: "pencil") { editing = true }
    }

    @ViewBuilder
    private func tile(_ item: LibraryItem, details: Bool, transition: Bool) -> some View {
        if let route = item.route {
            NavigationLink(value: route) {
                if transition {
                    tileLabel(item, details: details).musicMatchedTransitionSource(for: route)
                } else {
                    tileLabel(item, details: details)
                }
            }.buttonStyle(.plain)
        } else {
            NavigationLink(value: LibraryPage.songs) {
                tileLabel(item, details: details)
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func artwork(_ item: LibraryItem) -> some View {
        if item.route == nil {
            LibraryFavoritesArtwork(cornerRadius: 8)
        } else {
            ArtworkImage(url: item.cover, cornerRadius: item.isArtist ? 1_000 : 8)
        }
    }

    private func tileLabel(_ item: LibraryItem, details: Bool) -> some View {
        VStack(alignment: details ? .leading : .center, spacing: 5) {
            artwork(item)
                .aspectRatio(1, contentMode: .fit)
                .shadow(color: .black.opacity(0.11), radius: 5, y: 3)
            Text(item.title)
                .font(details ? .callout.weight(.medium) : .footnote.weight(.medium))
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                .frame(maxWidth: .infinity, alignment: details ? .leading : .center)
            if details && !item.subtitle.isEmpty {
                Text(item.subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
        }.contentShape(Rectangle())
    }
}
