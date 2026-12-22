import SwiftUI

struct LibraryOverview: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var library
    @Environment(\.dynamicTypeSize) private var typeSize

    private var pages: [LibraryPage] { settings.embeddedLibraryPages }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if library.isLoggedIn, pages.contains(.albums), !library.favoriteAlbums.isEmpty {
                    LibraryAlbumGrid(albums: Array(library.favoriteAlbums.prefix(6)))
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                }

                ForEach(pages) { page in
                    NavigationLink(value: page) {
                        HStack(spacing: 16) {
                            Image(systemName: page.systemImage)
                                .font(.title2)
                                .symbolRenderingMode(.monochrome)
                                .frame(width: 26)
                                .accessibilityHidden(true)
                            Text(page.title)
                                .font(.body)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.forward")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.vertical, 8)
                        .frame(minHeight: 54)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if page != pages.last {
                        Divider().padding(.leading, 42)
                    }
                }

                if case .failed(let message) = library.phase, library.profile == nil {
                    ConnectionUnavailableView(message: message) {
                        Task { await library.refresh(force: true) }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .overlay {
            if pages.isEmpty {
                ContentUnavailableView(
                    "ui.library.no_visible_pages",
                    systemImage: "rectangle.3.group",
                    description: Text("ui.settings.tab_layout.empty_pages_hint")
                )
            }
        }
        .navigationTitle("ui.ios.library.title")
        .toolbarTitleDisplayMode(typeSize.isAccessibilitySize ? .large : .inlineLarge)
        .refreshable { await library.refresh(force: true) }
        .task(id: settings.cookie) { await library.refresh() }
        .libraryErrorAlert()
    }
}
