#!/bin/sh
set -eu
cd "$(dirname "$0")"
work="$(mktemp -d "${TMPDIR:-/tmp}/vecto-ios.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
xcrun swiftc VECTO/Warehouse.swift VECTO/Team.swift Tests/main.swift -o "$work/check"
"$work/check"
xcodebuild -project VECTO.xcodeproj -scheme VECTO -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$work/Build" \
  CODE_SIGNING_ALLOWED=NO build
