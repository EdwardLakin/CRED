#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift test
node Release/icon.mjs
xcodegen generate
xcodebuild -project CRED.xcodeproj -scheme CRED -configuration Release \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
