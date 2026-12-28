#!/bin/bash
set -euo pipefail
# Use the same simulator and data container prepared by preview_simulator.sh.
device=$1
bundle=$2
mkdir -p build/probe
python3 Tools/Tests/prepare_drag_ui.py "$bundle"
dir=$(mktemp -d "$PWD/build/PlayerDrag/results.XXXXXX")
xcrun simctl terminate "$device" "$bundle" || true
status=0
xcodebuild test -project build/PlayerDrag/PlayerDragUITests.xcodeproj \
    -scheme PlayerDragUITests -destination "platform=iOS Simulator,id=$device" \
    -derivedDataPath "$PWD/build/PlayerDrag/DerivedData" -resultBundlePath "$dir/drag.xcresult" \
    -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
    ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO \
    2>&1 | tee build/probe/player-drag.log || status=$?

# Preserve screenshots on assertion failures as well as on success.
if [[ -d "$dir/drag.xcresult" ]]; then
    xcrun xcresulttool export attachments --path "$dir/drag.xcresult" \
        --output-path build/probe/player-drag || echo "Could not export XCTest attachments" >&2
fi
if [[ "$status" != 0 ]]; then
    xcrun simctl io "$device" screenshot build/probe/drag-failure.png || true
    exit "$status"
fi
grep -q "testDiagonalSeekKeepsPlayerPresented.*passed" build/probe/player-drag.log
grep -q "testTranslationTapAndSlide.*passed" build/probe/player-drag.log
grep -q "testPlaylistSearchCollapsesWhileScrolling.*passed" build/probe/player-drag.log
grep -q "testFavoritesSearchCollapsesWhileScrolling.*passed" build/probe/player-drag.log
