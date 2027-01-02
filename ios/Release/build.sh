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
xcodebuild -project CRED.xcodeproj -scheme CRED -derivedDataPath /private/tmp/Screens -configuration Release \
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

xcrun simctl boot "$simulator" || true
xcrun simctl bootstatus "$simulator" -b
xcrun simctl install "$simulator" /private/tmp/Screens/Build/Products/Release-iphonesimulator/CRED.app
xcrun simctl status_bar "$simulator" override --time 9:41 --batteryLevel 100 || true
for mode in capture review approve export; do
  xcrun simctl launch --terminate-running-process "$simulator" com.profixiq.cred.preview "$mode"
  sleep 9
  xcrun simctl io "$simulator" screenshot "/tmp/$mode.png"
  node -e 'require("sharp")("/tmp/"+process.argv[1]+".png").resize(850).webp({quality:90}).toBuffer().then(b=>b.toString("base64").match(/.{1,2500}/g).forEach((s,i)=>console.log("SCREEN",process.argv[1],i,s)))' "$mode"
done
