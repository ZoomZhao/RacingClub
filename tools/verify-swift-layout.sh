#!/bin/sh
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
unset SDKROOT
src="$root/native/ios/RacingClub"
out="$root/output/swift-layout"
mkdir -p "$out"
work=$(mktemp -d "$out/build.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
cp "$src"/Resources/* "$work/"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
/usr/bin/xcrun --sdk macosx swiftc -sdk "$sdk" -parse-as-library "$src"/*.swift "$root/tests/SwiftLayoutTests.swift" -o "$work/layout-tests"
"$work/layout-tests" "$out"
