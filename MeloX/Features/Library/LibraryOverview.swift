import SwiftUI

struct LibraryOverview: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var library
    @Environment(\.dynamicTypeSize) private var typeSize

    private var pages: [LibraryPage] { settings.embeddedLibraryPages }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if library.isLoggedIn, let id = library.profile?.id, !pages.isEmpty {
                    LibraryShelf(account: id) { categories }
                        .id(id)
                } else {
                    categories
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
        .libraryLoad(id: settings.cookie) { _ in
            Task { @MainActor in
                guard !Task.isCancelled else { return }
                await library.refresh()
            }
        }
        .libraryErrorAlert()
    }

    private var categories: some View {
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
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if page != pages.last {
                Divider().padding(.leading, 42)
            }
        }
    }
}
