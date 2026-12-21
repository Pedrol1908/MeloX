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
replace("MeloX/Features/Player/NowPlaying/NowPlayingControls.swift",
        ".onDisappear { scrub.cancel() }", """
        .onAppear {
            if song.id == 900_000 {
                scrub.editing(true, player: player)
                scrub.binding(for: player, maximum: progressMaximum).wrappedValue = 49
            }
        }
        .onDisappear { scrub.cancel() }""")
replace("MeloX/Features/Player/NowPlaying/NowPlayingQueuePage.swift",
        ".sheet(isPresented: $showsHistory) {", """
        .task {
            await ListeningPreviewProbe.waitForCapture("queue")
            if !Task.isCancelled { showsHistory = true }
        }
        .sheet(isPresented: $showsHistory) {""")
replace("MeloX/Features/Playlist/PlaylistDetailView.swift",
        "playlist = MeloXDesignPreview.toplist", """
            showsDownloadedOnly = true
            playlist = MeloXDesignPreview.toplist""")
p=Path("MeloX/Core/Networking/NeteaseAPI.swift")
s=p.read_text()
a=s.index("    func downloadSource(")
b=s.index("    private func requestDownloadSource(",a)
s=s[:a]+'''    func downloadSource(for song: Song, quality: MusicQuality) async throws -> PlaybackSource {
        PlaybackSource(url: URL(string:"http://127.0.0.1:8916/fixture.wav")!,bitrate:1411200,format:"wav",quality:.standard)
    }

'''+s[b:]
a=s.index("    func songDetails(")
b=s.index("{",a)+1
s=s[:b]+'\n        if ids.contains(where: { $0 < 2000 }) { throw URLError(.notConnectedToInternet) }\n'+s[b:]
p.write_text(s)
with wave.open("build/fixtures/fixture.wav","wb") as f:
    f.setparams((2,2,44100,0,'NONE',''))
    f.writeframes(b''.join(struct.pack('<h',int(1000*math.sin(i*0.06269)))*2 for i in range(44100*12)))
PY
device=$(xcrun simctl list -j devices available | python3 -c 'import json,sys; print(next(x["udid"] for k,v in json.load(sys.stdin)["devices"].items() if "iOS-27-" in k for x in v if x["name"]=="iPhone 17"))')
echo "Using iPhone 17 simulator $device"
xcodebuild -project MeloX.xcodeproj -scheme MeloX -configuration Debug -destination "platform=iOS Simulator,id=$device" -derivedDataPath build/Sim ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO DEBUG_INFORMATION_FORMAT=dwarf CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build >build/simulator.log 2>&1 || { grep -E 'error:|failed|FAILED' build/simulator.log | tail -45; exit 1; }
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b
xcrun simctl ui "$device" appearance dark
app="build/Sim/Build/Products/Debug-iphonesimulator/MeloX.app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
python3 -m http.server 8916 --bind 127.0.0.1 --directory build/fixtures &
server=$!
trap 'kill "$server" || true' EXIT
xcrun simctl install "$device" "$app"
docs="$(xcrun simctl get_app_container "$device" "$bundle" data)/Documents"
launch=$(SIMCTL_CHILD_MELOX_UI_PREVIEW=1 xcrun simctl launch --stdout=/tmp/meloxout --stderr=/tmp/meloxerr "$device" "$bundle" -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN)
echo "$launch"
pid=$(echo "$launch"|awk '{print $2}')
for i in {1..150}; do
    for name in scrub queue history downloads local; do
        if [[ ! -e "$docs/$name.done" ]] && grep -qs "^Capture $name$" "$docs/report.txt"; then
            xcrun simctl io "$device" screenshot "build/probe/$name.png"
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
python3 - <<'PY'
from pathlib import Path
import re
r = Path("build/probe/report.txt").read_text()
for name in ("scrub", "queue", "history", "downloads", "local"):
    assert Path(f"build/probe/{name}.png").stat().st_size > 10000
for line in ("Progress before release 36", "Downloaded 3 playlist tracks", "Promoted existing true",
             "Inserted replay true", "Returned to queue true"):
    assert line in r, line
for i in (1, 2):
    assert f"Recorded play {i}, downloading false, local false" in r
    assert f"Replay {i} playing true, local true" in r
    assert float(re.search(rf"Replay {i} progress ([0-9.]+)",r)[1]) > 0.25
assert "Recorded play 3, downloading true" in r and "Local file true" in r
assert "DONE" in r and "Playback error" not in r
PY
