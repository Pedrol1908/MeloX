import SwiftUI

@MainActor
@Observable
final class SearchTabState {
    var query = "" {
        didSet {
            if query != oldValue { resumeEditing() }
        }
    }
    var sourceID = "" {
        didSet {
            if sourceID != oldValue { resumeEditing() }
        }
    }
    var scope: SearchKind = .songs
    var suggestions: [String] = []
    var isPresented = false
    private(set) var submitted = false
    private(set) var inputLink: NeteaseMusicLink?

    var suggestionKeyword: String? {
        guard !submitted, sourceID.isEmpty, inputLink == nil else { return nil }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    // A selected suggestion is a completed search, not another round of typing.
    // Keep the field presented so iOS does not clear the selected text.
    func submit(_ text: String) {
        query = text
        submitted = true
        suggestions = []
    }

    private func resumeEditing() {
        submitted = false
        suggestions = []
        inputLink = sourceID.isEmpty ? NeteaseMusicLinkParser.parse(query) : nil
    }
}

struct SearchTabConfiguration: ViewModifier {
    @Environment(\.musicUsesSidebar) private var usesTabletNavigation
    @Environment(AppSettings.self) private var settings
    @Bindable var search: SearchTabState
    @FocusState private var fieldFocused: Bool

    func body(content: Content) -> some View {
        content
            .searchable(text: $search.query, isPresented: $search.isPresented, placement: usesTabletNavigation ? .navigationBarDrawer(displayMode: .always) : .automatic, prompt: "ui.search.prompt")
            .searchFocused($fieldFocused)
            .searchSuggestions {
                if search.suggestionKeyword != nil, settings.searchSuggestionsEnabled {
                    ForEach(search.suggestions, id: \.self) { suggestion in
                        Button {
                            search.submit(suggestion)
                        } label: {
                            Label {
                                Text(verbatim: suggestion).foregroundStyle(.red)
                            } icon: {
                                Image(systemName: "magnifyingglass")
                                    .symbolRenderingMode(.monochrome)
                                    .foregroundStyle(.red)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .onSubmit(of: .search) { search.submit(search.query) }
            .onChange(of: search.submitted) { _, submitted in
                if submitted { fieldFocused = false }
            }
            .searchScopes($search.scope) {
                if search.sourceID.isEmpty {
                    ForEach(SearchKind.allCases.filter {
                        $0 != .podcasts || settings.isContentFeatureEnabled(.podcasts)
                    }) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
            }
    }
}
