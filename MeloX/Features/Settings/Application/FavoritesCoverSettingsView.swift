import PhotosUI
import SwiftUI

struct FavoritesCoverSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var selection: PhotosPickerItem?
    @State private var showsPicker = false
    @State private var showsRemoveConfirmation = false
    @State private var showsError = false

    private var preferences: FavoritesCoverPreferences { settings.favoritesCover }

    var body: some View {
        Form {
            Section {
                LibraryFavoritesArtwork()
                    .frame(width: 166, height: 166)
                    .shadow(color: .black.opacity(0.16), radius: 12, y: 6)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .listRowBackground(Color.clear)
            }

            Section {
                ForEach(FavoritesCoverStyle.allCases, id: \.self) { style in
                    Button {
                        if style == .photo && preferences.photoURL == nil {
                            showsPicker = true
                        } else {
                            preferences.style = style
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: style.symbol)
                                .font(.title3)
                                .frame(width: 26)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(style.title).foregroundStyle(.primary)
                                Text(style.detail)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            if preferences.style == style {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(.vertical, 3)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(preferences.style == style ? .isSelected : [])
                }
            }

            if selection != nil {
                ProgressView("ui.favorites.cover.importing")
            } else if preferences.photoURL != nil {
                Section {
                    Button("ui.favorites.cover.replace", systemImage: "photo") { showsPicker = true }
                    Button("ui.favorites.cover.remove", systemImage: "trash", role: .destructive) {
                        showsRemoveConfirmation = true
                    }
                }
            }
        }
        .navigationTitle("ui.favorites.cover.title")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(selection != nil)
        .photosPicker(isPresented: $showsPicker, selection: $selection, matching: .images)
        .task(id: selection) {
            guard let selection else { return }
            defer { self.selection = nil }
            do {
                guard let data = try await selection.loadTransferable(type: Data.self) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try Task.checkCancellation()
                try await preferences.setPhoto(data)
            } catch {
                if !Task.isCancelled { showsError = true }
            }
        }
        .confirmationDialog("ui.favorites.cover.remove_hint", isPresented: $showsRemoveConfirmation,
                            titleVisibility: .visible) {
            Button("ui.favorites.cover.remove", role: .destructive) {
                do { try preferences.removePhoto() } catch { showsError = true }
            }
            Button("ui.common.cancel", role: .cancel) {}
        }
        .alert("ui.favorites.cover.error", isPresented: $showsError) {
            Button("ui.common.ok", role: .cancel) {}
        }
    }
}

private extension FavoritesCoverStyle {
    var symbol: String {
        switch self {
        case .playlist: "music.note.list"
        case .collage: "square.grid.2x2.fill"
        case .latest: "paintpalette"
        case .photo: "photo.on.rectangle"
        }
    }

    var detail: LocalizedStringKey {
        switch self {
        case .playlist: "ui.favorites.cover.playlist.detail"
        case .collage: "ui.favorites.cover.collage.detail"
        case .latest: "ui.favorites.cover.latest.detail"
        case .photo: "ui.favorites.cover.photo.detail"
        }
    }
}
