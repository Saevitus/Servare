#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

IPHONEOS_DEPLOYMENT_TARGET=17.0 cargo build --lib --target aarch64-apple-ios --release --locked
IPHONEOS_DEPLOYMENT_TARGET=17.0 cargo build --lib --target aarch64-apple-ios-sim --release --locked
MACOSX_DEPLOYMENT_TARGET=14.0 cargo build --lib --target aarch64-apple-darwin --release --locked
cargo build --lib --release --locked

staging=$(mktemp -d "${TMPDIR:-/tmp}/servare-ffi.XXXXXX")
trap 'rm -rf "$staging"' EXIT
generated="$staging/generated"
headers="$staging/headers"
mkdir -p "$generated" "$headers"

cargo run --release --locked --bin uniffi-bindgen -- generate \
    --library target/release/librust_core.dylib \
    --language swift \
    --out-dir "$generated"

awk '{ sub(/[[:blank:]]+$/, ""); print }' "$generated/rust_coreFFI.h" > "$headers/rust_coreFFI.h"
awk '{ sub(/[[:blank:]]+$/, ""); print }' "$generated/rust_coreFFI.modulemap" > "$headers/module.modulemap"
awk '{ sub(/[[:blank:]]+$/, ""); print }' "$generated/rust_core.swift" > "$staging/rust_core.swift"
xcodebuild -create-xcframework \
    -library target/aarch64-apple-ios/release/librust_core.a -headers "$headers" \
    -library target/aarch64-apple-ios-sim/release/librust_core.a -headers "$headers" \
    -library target/aarch64-apple-darwin/release/librust_core.a -headers "$headers" \
    -output "$staging/RustCoreFFI.xcframework"

framework=../ServareCore/RustCoreFFI.xcframework
rsync -a --delete "$staging/RustCoreFFI.xcframework/" "$framework/"
cp "$staging/rust_core.swift" ../ServareCore/Sources/ServareCore/rust_core.swift
printf 'XCFramework generated at %s\n' "$framework"
