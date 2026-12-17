#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -f .vendor/local/lib/libwhisper.a || ! -f .models/silero.bin || ! -f .models/base.en.bin ]]; then
  Scripts/prepare.sh
fi
config="release"
if [[ "$*" == *--debug* ]]; then config="debug"; fi
swift build --configuration "$config" -j 4
bin=$(swift build --configuration "$config" --show-bin-path)
out="$PWD/dist"
mkdir -p "$out" .scratch
stage=$(mktemp -d "${TMPDIR:-/tmp}/nova.XXXXXX")
trap 'rm -rf "$stage"' EXIT
bundle="$stage/Nova.app"
resources="$bundle/Contents/Resources"
mkdir -p "$bundle/Contents/MacOS" "$resources" "$stage/Nova.iconset"
cp "$bin/Nova" "$bundle/Contents/MacOS/Nova"
if [[ "$config" == "release" ]]; then
  # Keep the original binary and dSYM in .build for local debugging.
  xcrun strip -S -x "$bundle/Contents/MacOS/Nova"
fi
cp Resources/Info.plist "$bundle/Contents/"
cp Resources/*.txt .models/base.en.bin .models/silero.bin "$resources/"
cp .vendor/whisper.cpp/LICENSE "$resources/whisper.cpp-LICENSE.txt"
swift Scripts/Icon.swift "$stage/Nova.iconset"
iconutil -c icns -o "$resources/Nova.icns" "$stage/Nova.iconset"
xattr -cr "$bundle"
codesign --force --sign "${SIGN_IDENTITY:--}" --timestamp=none "$bundle"
codesign --verify --strict "$bundle"
# File Provider folders may attach FinderInfo to .app directories. Keep the
# archive in the project and install from the independently verified staging copy.
ditto -c -k --keepParent --norsrc --noextattr "$bundle" "$stage/Nova.zip"
mv "$stage/Nova.zip" "$out/Nova.zip"
echo "$out/Nova.zip"
if [[ "$*" == *--install* ]]; then
  dest="$HOME/Applications/Nova.app"
  mkdir -p "$HOME/Applications"
  if [[ -e "$dest" ]]; then
    [[ "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" == "dev.culpen90.NovaAssistant" ]] || { echo 'Another app is already named Nova.'; exit 1; }
    if pgrep -f "^$dest/Contents/MacOS/Nova" >/dev/null; then echo 'Quit Nova before updating.'; exit 1; fi
    mv "$dest" "$stage/installed-backup.app"
  fi
  if ! ditto --norsrc --noextattr "$bundle" "$dest" || ! codesign --verify --strict "$dest"; then
    if [[ -e "$dest" ]]; then mv "$dest" "$stage/partial.app"; fi
    if [[ -e "$stage/installed-backup.app" ]]; then mv "$stage/installed-backup.app" "$dest"; fi
    exit 1
  fi
  echo "Installed $dest"
fi
