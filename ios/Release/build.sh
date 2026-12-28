#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift test
node Release/icon.mjs
xcodegen generate
xcodebuild -project CRED.xcodeproj -scheme CRED -configuration Release \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
# Exercise UIKit/PDFKit with synthetic evidence on an available iPhone simulator.
simulator=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
devices=json.load(sys.stdin)["devices"]
phones=[d["udid"] for runtime in sorted(devices,reverse=True) if ".iOS-" in runtime
        for d in devices[runtime] if d["name"].startswith("iPhone")]
if not phones: sys.exit("An iPhone simulator is required for report checks")
print(phones[0])')
xcodebuild -project CRED.xcodeproj -scheme CREDReportTests \
  -destination "platform=iOS Simulator,id=$simulator" -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO test
