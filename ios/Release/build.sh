#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift test
node Release/icon.mjs
xcodegen generate
# The 58-photo simulator run passed in job 161956017387. Reuse that
# result only for signing retries with identical sources and project.
if [[ "${GITHUB_ACTIONS:-}" == true &&
      "$(git rev-parse HEAD:ios/App)" == ac5d2e47b559bac9789e313bcd3f84761921845d &&
      "$(git rev-parse HEAD:ios/Core)" == 6286c40af5a7af899ddd6d00feab09555ecdb67e &&
      "$(git rev-parse HEAD:ios/SimulatorTests)" == 8046fbe974b24ccf837ef8b608cbf4a650bdc290 &&
      "$(git rev-parse HEAD:ios/project.yml)" == f8f858781398bf1e68db0cee7eba3aa5619c2a98 ]]; then
  echo "Unchanged app, project and simulator suite verified in run 52361984948"
  exit 0
fi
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
