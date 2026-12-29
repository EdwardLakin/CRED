#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -version
sdk=$(xcrun --sdk iphoneos --show-sdk-version)
echo "CRED build SDK: iOS $sdk"
[[ "$sdk" == 27.* ]] || { echo "::error::Expected the iOS 27 SDK"; exit 1; }
swift test
node Release/icon.mjs
bash Release/fetch_voice_a_model.sh
xcodegen generate
xcodebuild -project CRED.xcodeproj -scheme CRED -configuration Release \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
# Exercise UIKit/PDFKit with synthetic evidence on an available iPhone simulator.
simulator=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
devices=json.load(sys.stdin)["devices"]
phones=[d for runtime in sorted(devices,reverse=True) if ".iOS-" in runtime
        for d in devices[runtime] if d["name"].startswith("iPhone")]
if not phones: sys.exit("An iPhone simulator is required for report checks")
standard=[d for d in phones if d["name"] in ("iPhone 17", "iPhone 17 Pro", "iPhone 16 Pro")]
regular=[d for d in phones if "Duo" not in d["name"]]
print((standard or regular or phones)[0]["udid"])')
xcodebuild -project CRED.xcodeproj -scheme CREDReportTests \
  -destination "platform=iOS Simulator,id=$simulator" -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO test
