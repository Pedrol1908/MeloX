"""Run the iOS search state and request handlers with delayed mock responses."""
from pathlib import Path
import subprocess
import tempfile

from test_playback_song_switch import method


ROOT = Path(__file__).resolve().parents[2]
SEARCH = ROOT / "MeloX/Features/Search"
state = (SEARCH / "SearchTabConfiguration.swift").read_text()
view = (SEARCH / "SearchView.swift").read_text()
source = r'''
import Foundation
import Observation

enum SearchKind: Hashable { case songs, albums }
struct Song { let id: Int; var name = "sample" }
struct SearchPayload {
    let songs: [Song]?
    let albums, artists, playlists, podcasts: [Int]?
}
enum LoadingPhase { case loading, loaded, failed(String) }
typealias NeteaseMusicLink = Int
enum NeteaseMusicLinkParser {
    static func parse(_ s: String) -> NeteaseMusicLink? {
        s == "https://music.163.com/song?id=1" ? 1 : nil
    }
}
struct Settings { var searchSuggestionsEnabled = true }
// STATE
// REQUEST
@MainActor final class API {
    var searches = [String](), suggestions = [String]()
    func searchSuggestions(_ keywords: String) async throws -> [String] {
        suggestions.append(keywords)
        try? await Task.sleep(for: .milliseconds(120))
        return ["first", "second"]
    }
    func search(_ keywords: String, kind: SearchKind) async throws -> SearchPayload {
        searches.append(keywords)
        if keywords == "slow" { try? await Task.sleep(for: .milliseconds(120)) }
        return SearchPayload(songs: [Song(id: 1, name: keywords), Song(id: 2), Song(id: 3)],
                             albums: nil, artists: nil, playlists: nil, podcasts: nil)
    }
    func songDetails(ids: [Int]) async throws -> [Song] {
        try? await Task.sleep(for: .milliseconds(30))
        return [Song(id: 3), Song(id: 2, name: "detailed")]
    }
}
@MainActor final class TestView {
    let api = API(), search = SearchTabState()
    var settings = Settings()
    var phase = LoadingPhase.loaded
    var resultCache = SearchResultCache()
    var songs = [Song](), albums = [Int](), artists = [Int](), playlists = [Int](), podcasts = [Int]()
    var linkedSong: Song?
    var completedRequest: SearchRequest?
    func resolve(_ link: Int, for request: SearchRequest) async { fatalError() }
    // METHODS
    func run() async throws {
        search.query = "f"
        precondition(currentRequest == nil)
        await loadSuggestions(for: suggestionKeyword)
        precondition(currentRequest == nil && api.searches.isEmpty)
        search.scope = .albums
        precondition(currentRequest == nil)
        search.scope = .songs
        let first = search.suggestions[0]
        search.submit(first)
        precondition(search.query == "first" && search.suggestions.isEmpty && suggestionKeyword == nil)
        await loadSuggestions(for: suggestionKeyword)
        await performSearch(currentRequest!)
        precondition(api.searches == ["first"] && api.suggestions == ["f"])
        precondition(songs.map(\.id) == [1,2,3] && songs[1].name == "detailed")
        search.submit(first)
        await performSearch(currentRequest!)
        precondition(api.searches == ["first"])
        search.query = "more"
        precondition(suggestionKeyword == "more" && currentRequest == nil)
        let pending = Task { await self.loadSuggestions(for: self.suggestionKeyword) }
        while api.suggestions.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        search.submit(search.query)
        await pending.value
        precondition(search.suggestions.isEmpty && currentRequest?.query == "more")
        await performSearch(currentRequest!)
        precondition(api.searches == ["first", "more"])
        search.scope = .albums
        precondition(currentRequest?.kind == .albums)
        search.scope = .songs
        search.query = "first"
        await loadSuggestions(for: suggestionKeyword)
        precondition(currentRequest == nil && search.suggestions.first == search.query)
        search.submit(search.suggestions[0])
        await performSearch(currentRequest!)
        precondition(api.searches == ["first", "more", "first"] && suggestionKeyword == nil)
        search.query = "https://music.163.com/song?id=1"
        precondition(search.inputLink == 1 && currentRequest != nil && suggestionKeyword == nil)
        search.query = "manual"
        precondition(search.inputLink == nil && currentRequest == nil)
        search.sourceID = "external"
        precondition(currentRequest == nil && suggestionKeyword == nil)
        search.sourceID = ""
        precondition(currentRequest == nil && suggestionKeyword == "manual")
        settings.searchSuggestionsEnabled = false
        precondition(currentRequest?.query == "manual" && suggestionKeyword == nil)
        await performSearch(currentRequest!)
        precondition(api.searches.last == "manual")
        settings.searchSuggestionsEnabled = true
        search.query = "  "
        precondition(currentRequest?.query == "" && suggestionKeyword == nil)
        await performSearch(currentRequest!)
        precondition(songs.isEmpty && api.searches.last == "manual")
        search.submit("slow")
        let slow = Task { await self.performSearch(self.currentRequest!) }
        while api.searches.last != "slow" { try await Task.sleep(for: .milliseconds(5)) }
        search.submit("new")
        await performSearch(currentRequest!)
        await slow.value
        precondition(songs.first?.name == "new" && completedRequest == currentRequest)
        print("PASS: wait for selection, first suggestion, same text, keyboard, scopes, links, external source, suggestions off, stale responses, partial song details")
    }
}
@main struct Checks {
    @MainActor static func main() async throws { try await TestView().run() }
}
'''
source = source.replace("// STATE", state[state.index("@MainActor"):state.index("struct SearchTabConfiguration")])
source = source.replace("// REQUEST", method(view, "private struct SearchRequest").replace("private struct", "struct"))
source = source.replace("// METHODS", "\n".join(method(view, "    private " + sig) for sig in (
    "var trimmedQuery:", "var currentRequest:", "var suggestionKeyword:", "func loadSuggestions(",
    "func performSearch(", "func apply(", "func clearResults("
)))
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory)
    (path / "Search.swift").write_text(source)
    subprocess.run(["swiftc", "-parse-as-library", path / "Search.swift",
                    ROOT / "MeloX/Core/Search/SearchResultCache.swift", "-o", path / "run"], check=True)
    subprocess.run([path / "run"], timeout=15, check=True)
