#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="${BUILD_DIR:-$ROOT/build}"
PROJECT="$ROOT/MeloX.xcodeproj"
BUILD_VARIANT="${MELOX_BUILD_BUNDLE_VARIANT:-legacy}"
SCHEME="MeloX"
XCODE_OPTIONS=(-configuration Release)
APP_NAME="MeloX"
DERIVED_DATA="$BUILD/DerivedData-iOS"
STAGING="$BUILD/IPA"
if [[ "$BUILD_VARIANT" == "dev2" ]]; then
  DEV2_VERSION="2.3.12"
  IPA_PATH="$BUILD/MeowX-$DEV2_VERSION-with-Watch-unsigned.ipa"
  NO_WATCH_IPA_PATH="$BUILD/MeowX-$DEV2_VERSION-iPhone-unsigned.ipa"
else
  IPA_PATH="$BUILD/MeloX-iOS-unsigned.ipa"
  NO_WATCH_IPA_PATH="$BUILD/MeloX-iOS-no-watch-unsigned.ipa"
fi
RELEASE_NOTES_PATH="$BUILD/ReleaseNotes.json"
RELEASE_NOTES_MARKDOWN_PATH="$BUILD/ReleaseNotes.md"
TEMPORARY_PROJECT=""
TEMPORARY_WATCH_INFO=""

cleanup_temporary_build_inputs() {
  if [[ -n "$TEMPORARY_PROJECT" && -d "$TEMPORARY_PROJECT" ]]; then
    rm -rf -- "$TEMPORARY_PROJECT"
  fi
  if [[ -n "$TEMPORARY_WATCH_INFO" && -f "$TEMPORARY_WATCH_INFO" ]]; then
    rm -f -- "$TEMPORARY_WATCH_INFO"
  fi
}

trap cleanup_temporary_build_inputs EXIT INT TERM

rm -rf "$DERIVED_DATA" "$STAGING"
rm -f "$IPA_PATH" "$NO_WATCH_IPA_PATH" "$RELEASE_NOTES_PATH" "$RELEASE_NOTES_MARKDOWN_PATH"
mkdir -p "$BUILD"

case "$BUILD_VARIANT" in
  legacy)
    # GitHub CI、Release 和 Telegram 继续使用原有发布身份。只修改临时
    # xcodeproj/Info.plist 副本，避免污染当前用于 TestFlight 的项目配置。
    TEMPORARY_PROJECT="$ROOT/.MeloX-Legacy-Build-$$.xcodeproj"
    TEMPORARY_WATCH_INFO="$BUILD/MeloXWatch-Legacy-Info-$$.plist"

    if [[ -e "$TEMPORARY_PROJECT" || -e "$TEMPORARY_WATCH_INFO" ]]; then
      echo "Temporary build input already exists; refusing to overwrite / 临时构建输入已存在，拒绝覆盖"
      exit 1
    fi

    ditto --norsrc "$PROJECT" "$TEMPORARY_PROJECT"
    ditto --norsrc "$ROOT/MeloXWatch/Info.plist" "$TEMPORARY_WATCH_INFO"

    # Scheme containers must follow the renamed project in the build copy.
    TEMPORARY_PROJECT_NAME="$(basename "$TEMPORARY_PROJECT")"
    find "$TEMPORARY_PROJECT" -name '*.xcscheme' -type f -exec \
      sed -i '' \
        -e "s#container:MeloX.xcodeproj#container:$TEMPORARY_PROJECT_NAME#g" \
        {} +

    sed -i '' \
      -e 's/azki\.moye\.MeloX/moye.MeloX/g' \
      -e 's/LAW363CUU8/YG7LA7A4T5/g' \
      -e "s#INFOPLIST_FILE = MeloXWatch/Info.plist;#INFOPLIST_FILE = \"$TEMPORARY_WATCH_INFO\";#g" \
      "$TEMPORARY_PROJECT/project.pbxproj"
    /usr/libexec/PlistBuddy \
      -c "Set :WKCompanionAppBundleIdentifier moye.MeloX" \
      "$TEMPORARY_WATCH_INFO"

    PROJECT="$TEMPORARY_PROJECT"
    EXPECTED_APP_BUNDLE_ID="moye.MeloX"
    EXPECTED_WIDGET_BUNDLE_ID="moye.MeloX.LyricsWidget"
    EXPECTED_WATCH_BUNDLE_ID="moye.MeloX.watchkitapp"
    ;;
  dev2)
    # Separate installation, widget and watch companion. Keep the executable and credits intact.
    EXPECTED_APP_BUNDLE_ID="com.pedrol1908.meowx.dev2"
    EXPECTED_WIDGET_BUNDLE_ID="$EXPECTED_APP_BUNDLE_ID.LyricsWidget"
    EXPECTED_WATCH_BUNDLE_ID="$EXPECTED_APP_BUNDLE_ID.watchkitapp"
    IFS=. read -r major minor patch <<< "$DEV2_VERSION"
    printf -v DEV2_BUILD '91%d%02d%02d' "$major" "$minor" "$patch"
    XCODE_OPTIONS+=(
      "MELOX_IOS_IDENTIFIER=$EXPECTED_APP_BUNDLE_ID"
      "MELOX_IOS_NAME=MeowX"
      "MELOX_IOS_SCHEME=meowx"
      "MARKETING_VERSION=$DEV2_VERSION"
      "CURRENT_PROJECT_VERSION=$DEV2_BUILD"
    )
    ;;
  testflight)
    # TestFlight 使用项目当前的 App Store Connect 身份。
    EXPECTED_APP_BUNDLE_ID="azki.moye.MeloX"
    EXPECTED_WIDGET_BUNDLE_ID="azki.moye.MeloX.LyricsWidget"
    EXPECTED_WATCH_BUNDLE_ID="azki.moye.MeloX.watchkitapp"
    ;;
  *)
    echo "Unknown MELOX_BUILD_BUNDLE_VARIANT / 未知构建变体：${BUILD_VARIANT}"
    echo "Available values / 可用值：legacy, dev2, testflight"
    exit 1
    ;;
esac

echo "========== Build iOS Release / 构建 iOS Release（${BUILD_VARIANT}）=========="

if [[ "$BUILD_VARIANT" == "dev2" ]]; then
  xcodebuild -resolvePackageDependencies -project "$PROJECT" -scheme "$SCHEME" \
    -derivedDataPath "$DERIVED_DATA" -clonedSourcePackagesDirPath "$DERIVED_DATA/SourcePackages"
  python3 "$ROOT/Tools/Build/prepare_lyric_spring.py" "$DERIVED_DATA"
  XCODE_OPTIONS+=(-clonedSourcePackagesDirPath "$DERIVED_DATA/SourcePackages" -disableAutomaticPackageResolution
                  'OTHER_SWIFT_FLAGS=$(inherited) -DMEOWX_LYRIC_SPRING')
fi

xcodebuild clean build \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  "${XCODE_OPTIONS[@]}" \
  -destination "generic/platform=iOS" \
  -derivedDataPath "$DERIVED_DATA" \
  REGISTER_APP_GROUPS=NO \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_ENTITLEMENTS="" \
  DEVELOPMENT_TEAM="" \
  PROVISIONING_PROFILE="" \
  PROVISIONING_PROFILE_SPECIFIER=""

if [[ "$BUILD_VARIANT" == "dev2" ]]; then
  python3 "$ROOT/Tools/Build/prepare_lyric_spring.py" "$DERIVED_DATA" --verify
fi

APP_PATH="$(find "$DERIVED_DATA/Build/Products/Release-iphoneos" -maxdepth 2 -name "$APP_NAME.app" -type d -print -quit)"

if [[ -z "$APP_PATH" ]]; then
  echo "iOS build artifact not found / 找不到 iOS 构建产物：$APP_NAME.app"
  exit 1
fi

if [[ ! -f "$APP_PATH/ReleaseNotes.json" || ! -f "$APP_PATH/ReleaseNotes.md" ]]; then
  echo "Release-note metadata or Markdown is missing / 构建产物中缺少更新日志元数据或 Markdown"
  exit 1
fi

WIDGET_PATH="$APP_PATH/PlugIns/MeloXLyricsWidget.appex"
WATCH_PATH="$APP_PATH/Watch/MeloX Watch App.app"

assert_bundle_identifier() {
  local bundle_path="$1"
  local expected_bundle_id="$2"
  local product_name="$3"
  local actual_bundle_id

  if [[ ! -f "$bundle_path/Info.plist" ]]; then
    echo "$product_name Info.plist not found / 找不到 Info.plist：$bundle_path"
    exit 1
  fi

  actual_bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$bundle_path/Info.plist")"
  if [[ "$actual_bundle_id" != "$expected_bundle_id" ]]; then
    echo "$product_name Bundle ID does not match $BUILD_VARIANT requirements / Bundle ID 不符合构建要求"
    echo "Expected / 期望：$expected_bundle_id"
    echo "Actual / 实际：$actual_bundle_id"
    exit 1
  fi
}

assert_bundle_identifier "$APP_PATH" "$EXPECTED_APP_BUNDLE_ID" "MeloX"
assert_bundle_identifier "$WIDGET_PATH" "$EXPECTED_WIDGET_BUNDLE_ID" "MeloXLyricsWidget"
assert_bundle_identifier "$WATCH_PATH" "$EXPECTED_WATCH_BUNDLE_ID" "MeloX Watch App"

if [[ "$BUILD_VARIANT" == "dev2" ]]; then
  for target in "$APP_PATH" "$WIDGET_PATH" "$WATCH_PATH"; do
    [[ "$(plutil -extract CFBundleShortVersionString raw "$target/Info.plist")" == "$DEV2_VERSION" ]]
    [[ "$(plutil -extract CFBundleVersion raw "$target/Info.plist")" == "$DEV2_BUILD" ]]
  done
  [[ "$(plutil -extract CFBundleDisplayName raw "$APP_PATH/Info.plist")" == "MeowX" ]]
  [[ "$(plutil -extract CFBundleDisplayName raw "$WATCH_PATH/Info.plist")" == "MeowX" ]]
  [[ "$(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes.0 raw "$APP_PATH/Info.plist")" == "meowx" ]]
  # Localized widget names override Info.plist. Only touch the unsigned build product.
  for strings in "$WIDGET_PATH"/*.lproj/InfoPlist.strings; do
    [[ -f "$strings" ]] || continue
    name="$(plutil -extract CFBundleDisplayName raw "$strings")"
    plutil -replace CFBundleDisplayName -string "${name/MeloX/MeowX}" "$strings"
  done
fi

if [[ "$BUILD_VARIANT" == "legacy" || "$BUILD_VARIANT" == "dev2" ]]; then
  WATCH_COMPANION_BUNDLE_ID="$(
    /usr/libexec/PlistBuddy \
      -c 'Print :WKCompanionAppBundleIdentifier' \
      "$WATCH_PATH/Info.plist"
  )"
  if [[ "$WATCH_COMPANION_BUNDLE_ID" != "$EXPECTED_APP_BUNDLE_ID" ]]; then
    echo "Watch Companion Bundle ID does not match legacy requirements / Bundle ID 不符合 legacy 构建要求"
    echo "Expected / 期望：$EXPECTED_APP_BUNDLE_ID"
    echo "Actual / 实际：$WATCH_COMPANION_BUNDLE_ID"
    exit 1
  fi
fi

ditto --norsrc "$APP_PATH/ReleaseNotes.json" "$RELEASE_NOTES_PATH"
ditto --norsrc "$APP_PATH/ReleaseNotes.md" "$RELEASE_NOTES_MARKDOWN_PATH"

echo "========== Create unsigned IPA / 生成未签名 IPA =========="

mkdir -p "$STAGING/Payload"
ditto --norsrc "$APP_PATH" "$STAGING/Payload/$APP_NAME.app"
ditto -c -k --norsrc --keepParent "$STAGING/Payload" "$IPA_PATH"
# Copy the compressed entries directly so both variants use the same iOS build.
zip -qd "$IPA_PATH" "Payload/$APP_NAME.app/Watch/*" --out "$NO_WATCH_IPA_PATH"

for ipa in "$IPA_PATH" "$NO_WATCH_IPA_PATH"; do
  unzip -tq "$ipa"
  ls -lh "$ipa"
done
