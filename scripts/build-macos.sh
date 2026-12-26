#!/bin/bash
set -euo pipefail

if [[ "$(uname -s)" != Darwin ]]; then
  echo "Sestavení Pinwork.app vyžaduje macOS s Xcode a Flutterem." >&2
  exit 1
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root/app"
flutter pub get --enforce-lockfile
flutter build macos --release --no-pub

bundle="$PWD/build/macos/Build/Products/Release/Pinwork.app"
mkdir -p "$root/dist"
stage="$(mktemp -d "$root/dist/.macos-build.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
archive="$stage/Pinwork-macOS.zip"
ditto -c -k --sequesterRsrc --keepParent "$bundle" "$archive"
ditto -x -k "$archive" "$stage/check"
app="$stage/check/Pinwork.app"
exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")"
test -x "$app/Contents/MacOS/$exe"
codesign --verify --deep --strict "$app"
lipo -archs "$app/Contents/MacOS/$exe"
mv -f "$archive" "$root/dist/Pinwork-macOS.zip"
echo "Balíček je připraven v dist/Pinwork-macOS.zip"
