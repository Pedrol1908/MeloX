#!/bin/bash
set -euo pipefail
# Simulator-only fixtures, confined to the disposable checkout.
if [[ "$GITHUB_ACTIONS" != true || "$GITHUB_JOB" != simulator ]]; then
    echo "Run only in the disposable simulator job" >&2
    exit 1
fi
mkdir -p build/probe build/fixtures
python3 - <<'PY'
from pathlib import Path
import math, struct, wave
def replace(file, before, after):
    path = Path(file)
    text = path.read_text()
    assert text.count(before) == 1, (file, before)
    path.write_text(text.replace(before, after))

replace("MeloX/App/MeloXApp.swift", "ContentView(initialTab: settings.launchTab)", "ListeningPreviewProbe()")
Path("MeloX/App/ListeningPreviewProbe.swift").write_text(Path("Tools/Tests/ListeningPreviewProbe.swift").read_text())
replace("MeloX/Core/Lyrics/LyricsStore.swift", "final class LyricsStore {", """final class LyricsStore {
    func setPreviewLines(_ lines: [LyricLine]) { lyrics = lines }
    func installProcessingFixture(_ input: ResolvedLyrics) async {
        receive(input)
        await processingTask?.value
    }
""")
replace("MeloX/App/DesignPreviewSupport.swift", "LyricLine(time: Double(index * 12), duration: 12, text: text)", """
                let translations = ["Let the music stay with you", "Through the afternoon", "Hold on to the melody",
                                    "Between each breath", "Hear your own voice", "Let today slow down"]
                let start = max(0, Double(index * 12) - 3.5)
                let syllables = text.enumerated().map { offset, character in
                    LyricSyllable(text: String(character), startTime: start + Double(offset),
                                  endTime: start + Double(offset + 1))
                }
                return LyricLine(time: start, duration: 12, text: text, syllables: syllables,
                                 translation: translations[index])""")
replace("MeloX/App/DesignPreviewSupport.swift", 'let names = ["此刻的音乐",',
        'let names = ["此刻的音乐 (An Evening in the City)",')
# Exercise the actual tab bar and library navigation without a user account.
library = Path("MeloX/Core/Library/LibraryStore.swift")
replace(library, "        !settings.cookie.trimmingCharacters",
        "        profile?.id == -42 || !settings.cookie.trimmingCharacters")
replace(library, "    func refresh(force: Bool = false) async {",
        "    func refresh(force: Bool = false) async {\n        if profile?.id == -42 { return }")
library.write_text(library.read_text() + """
extension LibraryStore {
    func installPreviewLibrary() {
        profile = AccountProfile(id: -42, nickname: "MeloX", avatarURLString: nil,
            backgroundURLString: nil, signature: nil, follows: nil, followeds: nil,
            eventCount: nil, playlistCount: nil, playlistBeSubscribedCount: nil)
        likedPlaylistID = 900_000
        likedPlaylistArtworkURL = MeloXDesignPreview.toplist.artworkURL
        favoriteSongs = MeloXDesignPreview.songs + [
            Song(id: 900_099, name: "夜航", artists: [],
                 album: Album(id: 900_099, name: "夜航", picURL: MeloXDesignPreview.toplist.coverURLString))
        ]
        favoriteSongIDs = favoriteSongs.map { $0.id }
        favoriteSongIDSet = Set(favoriteSongIDs)
        favoriteSongTotalCount = favoriteSongs.count
        favoriteSongsNextOffset = favoriteSongs.count
        favoriteArtists = [Artist(id: 900_000, name: "MeloX", picURL: MeloXDesignPreview.covers[1])]
        favoritePlaylists = MeloXDesignPreview.explorePlaylists
        favoritePlaylists[0].libraryAddedAt = 1_700_000_003_000
        favoriteAlbums = favoritePlaylists.prefix(10).map { item in
            let index = (item.id - 902_000) % MeloXDesignPreview.songs.count
            var album = Album(id: item.id, name: MeloXDesignPreview.songs[index].name,
                              picURL: MeloXDesignPreview.covers[(index + 2) % 3])
            album.libraryAddedAt = Double(1_700_000_000 + item.id)
            return album
        }
    }
}
""")
cloud = Path("MeloX/Core/Cloud/CloudMusicStore.swift")
replace(cloud, "    func refresh(force: Bool = false) async {", """
    func refresh(force: Bool = false) async {
        if MeloXDesignPreview.isEnabled {
            items = MeloXDesignPreview.songs.enumerated().map { index, song in
                let data = try! JSONEncoder().encode(song)
                let row: [String: Any] = ["simpleSong": try! JSONSerialization.jsonObject(with: data),
                                          "fileSize": (index + 1) * 12_000_000]
                return try! JSONDecoder().decode(CloudSong.self, from: JSONSerialization.data(withJSONObject: row))
            }
            totalCount = items.count
            usedSize = 252_000_000
            maxSize = 1_000_000_000
            return
        }""")
# Exercise the actual pin editor, restored selection and lower library grid.
replace("MeloX/Features/Library/LibraryShelf.swift", "        .sheet(isPresented: $editing,", """
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MeloXPreviewPins"))) { note in
            switch note.object as? String {
            case "edit": editing = true
            case "close": editing = false
            default: break
            }
        }
        .sheet(isPresented: $editing,""")
replace("MeloX/Features/Library/LibraryOverview.swift", "        ScrollView {", """
        ScrollViewReader { scroll in
        ScrollView {""")
replace("MeloX/Features/Library/LibraryOverview.swift", "        .navigationTitle(", """
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MeloXPreviewRecent"))) { _ in
            scroll.scrollTo("recent", anchor: .top)
        }
        }
        .navigationTitle(""")
replace("MeloX/Features/Library/LibraryShelf.swift", "                    .padding(.top, 22)", """
                    .id("recent")
                    .padding(.top, 22)""")
# Simulate the system route and the value returned by the accessory only.
# The real model parser, active-route checks, UID cache and UI still run.
replace("MeloX/Features/Player/NowPlaying/NowPlayingView.swift",
        "        .onPreferenceChange(LyricsMenuPresentedKey.self)", """
        .onReceive(NotificationCenter.default.publisher(for: .init("PreviewLyricsControls"))) { note in
            if let visible = note.object as? Bool { setAppleMusicLyricsControlsVisible(visible) }
        }
        .onPreferenceChange(LyricsMenuPresentedKey.self)""")
replace("MeloX/Features/Player/NowPlaying/AudioOutputPort.swift",
        "AVAudioSession.sharedInstance().currentRoute.outputs.map { AudioOutputPort($0) }",
        "ListeningPreviewProbe.previewOutputs")
replace("MeloX/Features/Player/NowPlaying/HeadphoneModelReader.swift",
        "        requestModel(for: port)", """
        let result = ListeningPreviewProbe.previewProduct.flatMap { HeadphoneIdentity.productModel($0) }
            ?? ListeningPreviewProbe.previewModel.flatMap { HeadphoneIdentity.modelNumber($0) }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard let self, self.route?.uid == port.uid else { return }
            self.finish(result)
        }""")
replace("MeloX/Features/Player/NowPlaying/NowPlayingAudioOutput.swift",
        "        .onAppear { refresh() }", """
        .onChange(of: output, initial: true) { _, value in ListeningPreviewProbe.observedOutput = value }
        .onAppear { refresh() }""")
replace("MeloX/Features/Cloud/CloudMusicView.swift", "            .fileImporter(", """
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MeloXPreviewManage"))) { _ in
                managingSpace = true
            }
            .fileImporter(""")
# Switch the actual tab selection and push the real favorites route on top of
# the playlists page. These hooks only exist in this disposable simulator app.
replace("MeloX/App/ContentView.swift", "            .onChange(of: selectedTab) { _, tab in", """
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MeloXPreviewNavigation"))) { note in
                switch note.object as? String {
                case "favorites": selectedTab = .librarySongs
                case "library": selectedTab = .library
                case "playerDrag": presentPlayer(page: .artwork)
                case "scrollPlaylist": navigate(to: .playlist(PlaylistRouteContext(ListeningPreviewProbe.collectionPlaylist)))
                case "playlists": navigationPaths[.library, default: NavigationPath()].append(LibraryPage.playlists)
                case "push": navigationPaths[.library, default: NavigationPath()].append(FavoritePlaylistRoute())
                case "pop": navigationPaths[.library] = NavigationPath()
                default: break
                }
            }
            .onChange(of: selectedTab) { _, tab in""")
library.write_text(library.read_text() + r"""
extension LibraryStore {
    func restorePreviewFavorites(_ rows: [Song], ids: [Int], artwork: URL?) throws {
        guard let profile else { preconditionFailure("Missing preview profile") }
        let cache = LibraryContentSnapshot(
            profile: profile, accountDetail: nil, favoriteSongs: rows,
            favoriteSongIDs: ids, hasLoadedFavoriteSongs: true, favoriteSongsNextOffset: rows.count,
            favoritePlaylists: favoritePlaylists, favoriteAlbums: favoriteAlbums, favoriteArtists: [],
            subscribedPodcasts: [], subscribedPodcastTotalCount: 0, subscribedPodcastsNextOffset: 0,
            hasMoreSubscribedPodcasts: false, recentSongs: [], likedPlaylistID: 3_448_218_456,
            likedPlaylistArtworkURL: artwork
        )
        let data = try JSONEncoder().encode(cache)
        restoreContent(try JSONDecoder().decode(LibraryContentSnapshot.self, from: data))
    }
}
""")
# Keep the controls in frame even when the host takes a minute to service simctl.
replace("MeloX/Features/Player/NowPlaying/NowPlayingView.swift",
        "guard usesAutoHidingAppleMusicInterface,\n                  showsLyricsControls,",
        "guard !MeloXDesignPreview.isEnabled, usesAutoHidingAppleMusicInterface,\n                  showsLyricsControls,")
# Observe the actual rendered columns in the visible list, not just the audio clock.
replace("MeloX/Features/Playlist/PlaylistTrackList.swift",
        "        bars(animated ? levels : still)", """
        bars(animated ? levels : still)
            .onChange(of: levels) { _, visibleLevels in
                if animated { ListeningPreviewProbe.meterFrames.append(visibleLevels) }
            }""")
replace("MeloX/Features/Playlist/PlaylistDetailView.swift",
        "if MeloXDesignPreview.isEnabled, id == MeloXDesignPreview.toplist.id {", """
        if id == ListeningPreviewProbe.collectionPlaylist.id {
            playlist = ListeningPreviewProbe.collectionPlaylist
            loadedTrackOffset = playlist?.tracks.count ?? 0
            phase = .loaded
            return
        }
        if MeloXDesignPreview.isEnabled, id == MeloXDesignPreview.toplist.id {""")
replace("MeloX/Features/Album/AlbumDetailView.swift",
        "        trackLocator.reset()", """
        if id == ListeningPreviewProbe.collectionAlbum.id {
            album = ListeningPreviewProbe.collectionAlbum
            songs = MeloXDesignPreview.songs
            phase = .loaded
            return
        }
        trackLocator.reset()""")
session = Path("MeloX/Core/Playback/Session/PlayerStore.swift")
s = session.read_text()
a = s.index("    private func loadCurrentSong(")
b = s.index("    private func playbackSourceRetryingTransientFailure", a)
body = s[a:b]
for call, event in [
    ("engine.unload()", "unload"),
    ("nowPlayingSession.setSong(", "nowPlaying"),
    ("let source: PlaybackSource", "resolve"),
    ("await engine.load(", "load"),
]:
    assert body.count(call) == 1
    body = body.replace(call, 'ListeningPreviewProbe.marks.append(("' + event + '", Date()))\n        ' + call)
session.write_text(s[:a] + body + s[b:] + """
extension PlayerStore {
    func setPreviewPlaying(_ playing: Bool) {
        isPlaying = playing
        reanchorPlaybackTimeline(to: progress, rate: 0)
        repeatMode = .all
        updateQueueModeIndicator()
        effectivePlaybackQuality = .lossless
    }

    func clearPreviewPlaybackMode() {
        repeatMode = .off
        updateQueueModeIndicator()
    }

    func installPreviewQueue() {
        let songs = MeloXDesignPreview.songs
        playbackQueue.replace(with: [songs[0], songs[1]], startingAt: 0)
        playbackQueue.insertNext(songs[2])
        playbackQueue.append(contentsOf: Array(songs.suffix(3)), origin: .automatic)
    }

    var isPlayingLocalFile: Bool { isUsingDownloadedSource && currentPlaybackSource?.url.isFileURL == true }
    var previewDecoderTime: TimeInterval { engine.currentPlaybackTime ?? 0 }
    func previewInterrupt(disconnected: Bool = false, suspended: Bool = false) {
        engine.onInterruptionBegan?(AudioSessionInterruptionBegan(
            routeDisconnected: disconnected, wasSuspended: suspended, reason: nil
        ))
    }
    func previewResume(_ signal: PlaybackInterruption.Signal) {
        engine.onResumptionSignal?(signal)
    }
    func previewManualPause() { setLocalPlaybackIntent(false) }
}
""")
# Log each point in the seek path without including media URLs or identifiers.
replace(session, "        engine.seek(to: clamped)", r"""
        ListeningPreviewProbe.marks.append(("seek input \(seconds) clamped \(clamped) duration \(duration)", Date()))
        engine.seek(to: clamped)""")
deck = "MeloX/Core/Playback/Engine/AudioPlaybackDeck.swift"
replace(deck, "        player.seek(to: max(seconds, 0))", r"""
        ListeningPreviewProbe.marks.append(("deck seek \(seconds)", Date()))
        player.seek(to: max(seconds, 0))""")
replace(deck, "        self.error = error", r"""
        ListeningPreviewProbe.marks.append(("deck error \(String(describing: error))", Date()))
        self.error = error""")
replace(deck, "            let completedSeek = isSeeking", r"""
            ListeningPreviewProbe.marks.append(("deck ready \(player.progress) duration \(player.duration)", Date()))
            let completedSeek = isSeeking""")
# Exercise the actual audio deck and interruption callbacks with a local file.
replace(session, "        // Consume at most once. A retry must get a fresh address, and we", """
        if song.id == 84 {
            return PlaybackSource(url: URL.documentsDirectory.appending(path: "cbr.mp3"),
                                  bitrate: 128000, format: "mp3", quality: .standard)
        }
        if song.id == 83 {
            return PlaybackSource(url: URL.documentsDirectory.appending(path: "spectrum.wav"),
                                  bitrate: 1411200, format: "wav", quality: .standard)
        }
        if song.id == 81 {
            return PlaybackSource(url: URL.documentsDirectory.appending(path: "interrupt.wav"),
                                  bitrate: 1411200, format: "wav", quality: .standard)
        }
        // Consume at most once. A retry must get a fresh address, and we""")
replace("MeloX/Core/Playback/Engine/AudioPlaybackEngine.swift",
        "        return session.secondaryAudioShouldBeSilencedHint || session.isOtherAudioPlaying",
        "        return ListeningPreviewProbe.otherAudioPlaying")
for call, event in [
    ("return prepared.source", "reusedURL"),
    ("self.preparedStream = PreparedStream(", "readyURL"),
    ("private func handlePlaybackEnded() async {", "ended"),
    ("self.isPlaying = true\n                self.isLoading = false", "playing")
]:
    mark = 'ListeningPreviewProbe.marks.append(("' + event + '", Date()))'
    replace(session, call, (call + "\n        " + mark) if call.endswith("{") else mark + "\n                " + call)
replace("MeloX/Core/Playback/Engine/AudioPlaybackEngine.swift",
        "_ = await activeDeck.load(source, startAt: target, autoplay: autoplay)",
        """ListeningPreviewProbe.marks.append(("sessionActive", Date()))
        _ = await activeDeck.load(source, startAt: target, autoplay: autoplay)""")
replace("MeloX/Core/Networking/NeteaseAPI+SearchSuggestions.swift",
        "// Mirrors search_suggest.js with type=mobile.", """
        ListeningPreviewProbe.suggestionTerms.append(keywords)
        if keywords.hasPrefix("午后") { return ["午后漫游", "午后咖啡"] }""")
p=Path("MeloX/Core/Networking/NeteaseAPI.swift")
s=p.read_text()
a=s.index("    func search(_ keywords:")
b=s.index("{",a)+1
s=s[:b]+"""
        ListeningPreviewProbe.searchTerms.append(keywords)
        if keywords.hasPrefix("午后") {
            let songs = MeloXDesignPreview.songs.filter { $0.name.hasPrefix(keywords) }
            return SearchPayload(songs: songs, albums: nil, artists: nil, playlists: nil, podcasts: nil)
        }
"""+s[b:]
# Keep the real quality selection, URL lookup, response decoding and retries.
replace("MeloX/Core/Networking/NeteaseDirectClient.swift",
        "        var requestData = data\n        let header = eapiHeader(", r'''
        if uri == "/api/song/enhance/player/url/v1",
           let id = [1111, 1112, 1113].first(where: { data["ids"] as? String == "[\($0)]" }) {
            precondition(timeoutInterval == 5)
            ListeningPreviewProbe.marks.append(("lookup\(id)", Date()))
            return try await send(url: URL(string: "http://127.0.0.1:8916/resolve/\(id)")!,
                                  form: [:], cookieHeaderOverride: "", timeoutInterval: timeoutInterval)
        }
        var requestData = data
        let header = eapiHeader(''')
s=s.replace("    private func securePlaybackURL(from source: String) -> URL? {",
            '''    private func securePlaybackURL(from source: String) -> URL? {
        if source.hasPrefix("http://127.0.0.1:8916/") { return URL(string: source) }''')
# Keep simulated failures on loopback instead of contacting the public fallback URL.
s=s.replace("            // YesPlayMusic 在未登录时使用网易云官方外链。",
            "            if [1111, 1112, 1113].contains(id) { throw error }\n            // YesPlayMusic 在未登录时使用网易云官方外链。")
a=s.index("    func downloadSource(")
b=s.index("    private func requestDownloadSource(",a)
s=s[:a]+'''    func downloadSource(for song: Song, quality: MusicQuality) async throws -> PlaybackSource {
        PlaybackSource(url: URL(string:"http://127.0.0.1:8916/fixture.wav")!,bitrate:1411200,format:"wav",quality:.standard)
    }

'''+s[b:]
a=s.index("    func songDetails(")
b=s.index("{",a)+1
s=s[:b]+'\n        if ids.contains(where: { $0 < 2000 || $0 == 900001 }) { throw URLError(.notConnectedToInternet) }\n'+s[b:]
p.write_text(s)
with wave.open("build/fixtures/fixture.wav","wb") as f:
    f.setparams((2,2,44100,0,'NONE',''))
    f.writeframes(b''.join(struct.pack('<h',int(1000*math.sin(i*0.06269)))*2 for i in range(44100*12)))
with wave.open("build/fixtures/spectrum.wav","wb") as f:
    f.setparams((2,2,44100,0,'NONE',''))
    tone = b''.join(struct.pack('<h',int((12600+8000*math.sin(i*math.tau*3/44100))*
                           (math.sin(i*0.014)+0.42*math.sin(i*0.12)+0.15*math.sin(i*0.65))))*2 for i in range(44100))
    f.writeframes(tone*90)
PY
sdk=$(xcrun --sdk iphonesimulator --show-sdk-version)
device=$(xcrun simctl list -j devices available | python3 -c '
import json, sys
prefix = "com.apple.CoreSimulator.SimRuntime.iOS-" + sys.argv[1].split(".")[0] + "-"
preferred = "com.apple.CoreSimulator.SimRuntime.iOS-" + sys.argv[1].replace(".", "-")
runtimes = json.load(sys.stdin)["devices"]
# Prefer the 393 x 852 pt reference screen on any matching runtime.
models = ["iPhone 16", "iPhone 15", "iPhone 14 Pro", "iPhone 17"]
matches = [(item["udid"], model, key) for model in models
           for key in sorted(runtimes, key=lambda k: k != preferred) if key.startswith(prefix)
           for item in runtimes[key] if item["name"] == model]
if not matches:
    raise SystemExit("Missing supported iPhone simulator for iOS " + sys.argv[1])
device, model, runtime = matches[0]
if model == "iPhone 17":
    # Current runner images may only have the latest phone pre-created.
    import subprocess
    result = subprocess.run(["xcrun", "simctl", "create", "MeowX Reference",
                             "com.apple.CoreSimulator.SimDeviceType.iPhone-16", runtime],
                            stdout=subprocess.PIPE, text=True)
    if result.returncode == 0 and result.stdout.strip():
        device, model = result.stdout.strip(), "iPhone 16"
print("Preview device", model, runtime, file=sys.stderr)
print(device)
' "$sdk")
echo "Using iPhone simulator $device, SDK $sdk"
# Exercise optimized async cleanup while retaining the debug-only fixtures.
swift_optimization=-Onone
if [[ "${MELOX_LIBRARY_PREVIEW_ONLY:-false}" == true ]]; then swift_optimization=-O; fi
xcodebuild -resolvePackageDependencies -project MeloX.xcodeproj -scheme MeloX \
    -derivedDataPath build/Sim -clonedSourcePackagesDirPath "$PWD/build/Sim/SourcePackages"
python3 Tools/Build/prepare_lyric_spring.py build/Sim
xcodebuild -clonedSourcePackagesDirPath "$PWD/build/Sim/SourcePackages" -disableAutomaticPackageResolution 'OTHER_SWIFT_FLAGS=$(inherited) -DMEOWX_LYRIC_SPRING' -project MeloX.xcodeproj -scheme MeloX -configuration Debug SWIFT_OPTIMIZATION_LEVEL="$swift_optimization" SWIFT_COMPILATION_MODE=wholemodule -destination "platform=iOS Simulator,id=$device" -derivedDataPath build/Sim ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO DEBUG_INFORMATION_FORMAT=dwarf CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build >build/simulator.log 2>&1 || { grep -E 'error:|failed|FAILED' build/simulator.log | tail -45; exit 1; }
python3 Tools/Build/prepare_lyric_spring.py build/Sim --verify
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b
xcrun simctl ui "$device" appearance dark
app="build/Sim/Build/Products/Debug-iphonesimulator/MeloX.app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
python3 -u Tools/Tests/preview_streams.py >build/probe/http.log 2>&1 &
server=$!
trap 'kill "$server" || true' EXIT
xcrun simctl install "$device" "$app"
docs="$(xcrun simctl get_app_container "$device" "$bundle" data)/Documents"
cp build/fixtures/fixture.wav "$docs/interrupt.wav"
cp build/fixtures/spectrum.wav "$docs/spectrum.wav"
cp vendor/AudioStreaming/Tests/AudioStreamingTests/Fixtures/cbr.mp3 "$docs/cbr.mp3"
export SIMCTL_CHILD_MELOX_SEEK_PREVIEW_ONLY="${MELOX_SEEK_PREVIEW_ONLY:-false}"
export SIMCTL_CHILD_MELOX_LIBRARY_PREVIEW_ONLY="${MELOX_LIBRARY_PREVIEW_ONLY:-false}"
launch=$(SIMCTL_CHILD_MELOX_UI_PREVIEW=1 xcrun simctl launch --stdout=/tmp/meloxout --stderr=/tmp/meloxerr "$device" "$bundle" -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN)
echo "$launch"
pid=$(echo "$launch"|awk '{print $2}')
for i in {1..480}; do
    for name in home-cards home-cards-motion library pins recent favorites-many favorites-nested favorites favorites-gradient favorites-collage favorites-photo cover-settings playlists albums search-tab cloud cloud-manage artwork headphones headphones-renamed headphones-beats headphones-max headphones-generic atmos-player paused atmos-lyrics scrub original lyrics-mixed atmos-settings queue playlist suggestions results dragging playlist-playing playlist-playing-b playlist-paused album-detail melisma-lyrics melisma-player melisma-background-settings melisma-lyrics-settings headphone-icon-settings headphones-remembered language-pronunciation language-hidden system-volume language-menu pronunciation-menu melisma-entry melisma-default melisma-processing melisma-custom volume-alignment volume-pressed melisma-word-lift melisma-estimated; do
        if [[ ! -e "$docs/$name.done" ]] && grep -qs "^Capture $name$" "$docs/report.txt"; then
            xcrun simctl io "$device" screenshot "build/probe/$name.png"
            if [[ "$name" == library || "$name" == favorites || "$name" == suggestions ]]; then
                xcrun simctl ui "$device" appearance light
                sleep 2
                xcrun simctl io "$device" screenshot "build/probe/$name-light.png"
                if [[ "$name" == library ]]; then xcrun simctl ui "$device" appearance dark; fi
            fi
            if [[ "$name" == albums ]]; then xcrun simctl ui "$device" appearance dark; fi
            touch "$docs/$name.done"
        fi
    done
    if grep -qs DONE "$docs/report.txt"; then break; fi
    if ! kill -0 "$pid" 2>/dev/null; then echo 'Playback probe exited'; break; fi
    sleep 1
done
cp "$docs/report.txt" build/probe/ || true
cat build/probe/report.txt || true
tail -50 /tmp/meloxerr || true
cp /tmp/meloxerr build/probe/stderr.txt || true
cp /tmp/meloxout build/probe/stdout.txt || true
if ! grep -qs DONE build/probe/report.txt; then
  sleep 5
  find "$HOME/Library/Logs/DiagnosticReports" -name 'MeloX*.ips' -exec cp {} build/probe/ \;
  if kill -0 "$pid" 2>/dev/null; then sample "$pid" 1 -file build/probe/sample.txt || true; fi
fi
if [[ "${MELOX_SEEK_PREVIEW_ONLY:-false}" == true ]]; then
    grep -q '^DONE' build/probe/report.txt
    bash Tools/Tests/run_player_drag_ui.sh "$device" "$bundle"
    exit
fi
# Keep the scrolling evidence even if a subsequent screenshot check fails.
bash Tools/Tests/run_player_drag_ui.sh "$device" "$bundle"
# The custom cover fixture is a bright red logo with a white note. Saving
# its file alone does not prove the header has replaced its placeholder.
swift - <<'SWIFT'
import AppKit
let url = URL(fileURLWithPath: "build/probe/favorites-photo.png")
let data = try Data(contentsOf: url)
let screenshot = NSBitmapImageRep(data: data)!.cgImage!
let w = screenshot.width
let h = screenshot.height
let region = CGRect(x: w / 4, y: h / 4, width: w / 2, height: h / 4)
let image = NSBitmapImageRep(cgImage: screenshot.cropping(to: region)!)
var red = 0
var white = 0
var total = 0
for x in stride(from: 0, to: image.pixelsWide, by: 12) {
    for y in stride(from: 0, to: image.pixelsHigh, by: 12) {
        guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
        total += 1
        if color.redComponent > 0.8 && color.greenComponent < 0.62 && color.blueComponent < 0.62 { red += 1 }
        if min(color.redComponent, color.greenComponent, color.blueComponent) > 0.9 { white += 1 }
    }
}
print("Custom cover pixels", red, white, total)
precondition(total > 0 && red * 4 > total && white * 25 > total, "Custom cover did not render")
// Check the actual simulator screenshots. A detached drawing test can pass
// while the mounted volume rail is hidden or covered by MPVolumeView.
let report = try String(contentsOfFile: "build/probe/report.txt", encoding: .utf8)
for name in ["system-volume", "volume-alignment", "volume-pressed"] {
    let line = report.split(separator: "\n").first { $0.hasPrefix("VolumeRail \(name) ") }!
    let values = line.split(separator: " ").dropFirst(2).compactMap { Double($0) }
    precondition(values.count == 5 && values[0] > 0 && values[1] > 0 && values[4] > 160)
    let data = try Data(contentsOf: URL(fileURLWithPath: "build/probe/\(name).png"))
    let shot = NSBitmapImageRep(data: data)!.cgImage!
    let sx = Double(shot.width) / values[0], sy = Double(shot.height) / values[1]
    let strip = CGRect(x: (values[2] + values[4] * 0.1) * sx, y: (values[3] - 14) * sy,
                       width: values[4] * 0.8 * sx, height: 28 * sy)
    let pixels = NSBitmapImageRep(cgImage: shot.cropping(to: strip)!)
    let middle = pixels.pixelsHigh / 2
    func brightness(_ x: Int, _ y: Int) -> CGFloat {
        let color = pixels.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
        return (color.redComponent + color.greenComponent + color.blueComponent) / 3
    }
    var visible = 0
    for x in 0..<pixels.pixelsWide {
        let background = (brightness(x, 2) + brightness(x, pixels.pixelsHigh - 3)) / 2
        if brightness(x, middle) - background > 0.045 { visible += 1 }
    }
    print("Mounted volume rail", name, visible, "/", pixels.pixelsWide)
    precondition(visible * 10 > pixels.pixelsWide * 8, "Blank or obstructed volume rail in \(name)")
}
// Sample the selected tab itself. Colored album artwork elsewhere is irrelevant.
for (file, center) in [("favorites", 0.32), ("favorites-collage", 0.32),
                       ("favorites-light", 0.32), ("library-light", 0.50),
                       ("favorites-nested", 0.50), ("library", 0.50), ("cloud", 0.68)] {
    let data = try Data(contentsOf: URL(fileURLWithPath: "build/probe/\(file).png"))
    let shot = NSBitmapImageRep(data: data)!.cgImage!
    let w = Double(shot.width), h = Double(shot.height)
    let target = CGRect(x: w * (center - 0.055), y: h * 0.908, width: w * 0.11, height: h * 0.065)
    let crop = NSBitmapImageRep(cgImage: shot.cropping(to: target)!)
    var accent = 0
    for x in stride(from: 0, to: crop.pixelsWide, by: 3) {
        for y in stride(from: 0, to: crop.pixelsHigh, by: 3) {
            guard let c = crop.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            // Glass adapts system blue to the artwork and appearance. Check that blue
            // dominates both other components, including the lighter dark-mode tint.
            if c.blueComponent > 0.80 && c.blueComponent - c.redComponent > 0.45
                && c.blueComponent - c.greenComponent > 0.12 {
                accent += 1
            }
        }
    }
    print("Blue tab samples", file, accent)
    precondition(accent > 100, "Expected blue selected tab in \(file), got \(accent) samples")
}
SWIFT
python3 - <<'PY'
from pathlib import Path
import os, re
r = Path("build/probe/report.txt").read_text()
screens = ("home-cards", "home-cards-motion", "library", "library-light", "pins", "recent", "favorites-light", "playlists", "albums",
           "favorites-gradient", "favorites-collage", "favorites-photo", "cover-settings", "search-tab",
           "favorites-many", "favorites-nested", "cloud", "cloud-manage", "artwork", "paused", "queue", "scrub", "original",
           "atmos-player", "atmos-lyrics", "lyrics-mixed", "atmos-settings", "headphones",
           "dragging", "playlist-playing", "playlist-playing-b", "playlist-paused", "album-detail",
           "melisma-lyrics", "melisma-player", "melisma-background-settings", "melisma-lyrics-settings",
           "headphones-max", "headphones-generic", "headphones-renamed", "headphones-beats",
           "headphone-icon-settings", "headphones-remembered", "language-pronunciation", "language-hidden",
           "system-volume", "language-menu", "pronunciation-menu", "melisma-entry", "melisma-default", "melisma-processing", "melisma-custom",
           "volume-alignment", "volume-pressed", "melisma-word-lift", "melisma-estimated")
assert "Reading anchor OK" in r and "Collection palette OK" in r and "Playlist window OK" in r
assert r.count("Relative seek OK") == 3
assert "Fallback word timing OK" in r
assert "Word lift OK: onset, rise, height, speed and restoration" in r
assert "Live pseudo timing on and off OK" in r
assert "Melisma custom spring default off, saved values, opt-out and independent reset OK" in r
assert "Melisma live opt-in and restore to original 98 percent OK" in r
assert "Lyric scale original:" in r
assert "System volume 7pt track and six transparent thumb states OK" in r
assert "System volume updates OK: delayed slider, stale values, replacement and fixed output" in r
assert "Volume press OK: centered 17pt" in r
assert "System volume pixel checks OK: centered 7pt capsule at mute, midpoint and full volume" in r
assert "Lyric spring OK for line and word timing, resync, replay and reduced motion" in r
assert "Language selection committed before animator completion" in r
assert r.count("Native language menu presented true") >= 3
assert "Language menu after cancel: presented false" in r
assert "Language menu selection, dismissal, hiding and restoration OK" in r
assert "Language menu order, icons, action titles, unavailable rows and motion OK" in r
assert "Headphone icon choice, rename, same name, route change, HDMI and reset OK" in r
assert "Per-port rename, distinct devices" in r
assert "Default, customized and reset navigation checked" in r
assert "Interruption recovery and cancellation OK" in r
assert "Hardware model and product ID checks OK" in r
assert "Up Next preserved playback order and reordered mixed sources" in r
assert "Playing row spectrum" in r
assert "Lyric drag OK: standalone" in r and "Lyric drag OK: stage" in r
assert r.count("Seek control OK") == 3 and r.count("Audio deck after seek") == 2
assert "deck error" not in r and "target 45.0" in r and "target 3.0" in r
assert "Melisma presentation pickers, persistence, restoration and reset OK" in r
assert "Melisma controls, backdrop and stage OK" in r
assert "Melisma timing OK" in r
assert r.count("MelismaFormats 1.3:") == 5
assert r.count("Melisma frame OK: translated true") == 2 and "Melisma frame OK: translated false" in r
assert "Fixture output changes OK" in r
assert "Decorative badge default, persistence and reset checked" in r
assert "Favorites navigation OK" in r
# An artwork-derived palette may override the system appearance in both captures.
assert Path("build/probe/favorites.png").stat().st_size > 10000
assert "Favorite covers checked, photo saved, restored and removed" in r
captures = [Path(f"build/probe/{name}.png").read_bytes() for name in screens]
assert all(len(image) > 10000 for image in captures)
assert len(set(captures)) == len(screens), "Unexpected duplicate library screen"
if os.environ.get("MELOX_LIBRARY_PREVIEW_ONLY") == "true":
    assert "DONE" in r
    print("Captured all library previews")
    raise SystemExit(0)
for name in ("scrub", "queue", "playlist", "suggestions", "suggestions-light", "results"):
    assert Path(f"build/probe/{name}.png").stat().st_size > 10000
assert Path("build/probe/suggestions.png").read_bytes() != Path("build/probe/results.png").read_bytes()
assert "Progress before release 36" in r
for i in (1, 2):
    assert f"Recorded play {i}, downloading false, local false" in r
    assert f"Replay {i} playing true, local true" in r
    assert float(re.search(rf"Replay {i} progress ([0-9.]+)",r)[1]) > 0.25
assert "Recorded play 3, downloading true" in r and "Local file true" in r
assert "DONE" in r and "Playback error" not in r
assert "Online first true" in r and "Auto advance true" in r
assert re.search(r"lookup1112 .*readyURL .*ended .*reusedURL ", r)
for name in ("Online", "Next"):
    assert float(re.search(rf"{name} progress ([0-9.]+)", r)[1]) > 0.15
requests = Path("build/probe/http.log").read_text().splitlines()
print(requests)
assert all(len(row.split()) == 2 for row in requests), requests
assert [row for row in requests if row.startswith("/direct.mp3 ")] == ["/direct.mp3 full"]
assert "/drop-probe bytes=0-1" in requests and requests.count("/drop-probe full") == 1
assert requests.count("/resolve/1111 resolve") == requests.count("/resolve/1112 resolve") == 1
assert requests.count("/resolve/1113 resolve") == 2
assert requests.count("/stall.mp3 full") == requests.count("/recovered.mp3 full") == 1
assert "Stalled stream recovered true" in r
assert float(re.search(r"Recovery progress ([0-9.]+)", r)[1]) > 0.15
assert "First suggestion 午后漫游, retained true, hidden true" in r
assert "Suggestions 午后\n" in r
assert "Searches before selection 0\n" in r
assert re.search(r"^Searches 午后漫游$", r, re.M)
PY
