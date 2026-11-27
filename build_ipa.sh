#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

build_root=$(mktemp -d "${TMPDIR:-/tmp}/servare-ipa.XXXXXX")
trap 'rm -rf "$build_root"' EXIT

xcodebuild build -project Servare.xcodeproj -scheme 'ServāreIOS' \
    -destination 'generic/platform=iOS' -configuration Release \
    -derivedDataPath "$build_root/DerivedData" CODE_SIGNING_ALLOWED=NO -quiet

mkdir "$build_root/Payload"
cp -R "$build_root/DerivedData/Build/Products/Release-iphoneos/ServareIOS.app" "$build_root/Payload/"
(cd "$build_root" && zip -qr Servare.ipa Payload)
mv -f "$build_root/Servare.ipa" ./Servare.ipa
printf 'Created Servare.ipa for signing and installation.\n'
