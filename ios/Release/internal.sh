#!/bin/bash
# Run only after the unsigned build succeeds, in the same trusted workspace.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${CRED_TEAM_ID:?missing Apple team}" "${CRED_BUNDLE_ID:?missing CRED identifier}"
: "${CRED_KEY_ID:?missing key ID}" "${CRED_ISSUER_ID:?missing issuer}" "${CRED_P8_BASE64:?missing signing key}"
[[ "$CRED_BUNDLE_ID" =~ ^com\.profixiq\.cred(\.preview)?$ ]] || exit 2
[[ "$CRED_TEAM_ID" =~ ^[A-Z0-9]{10}$ && "$CRED_KEY_ID" =~ ^[A-Z0-9]{10}$ ]] || exit 2
umask 077
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
key="$folder/AuthKey_$CRED_KEY_ID.p8"
printf '%s' "$CRED_P8_BASE64" | base64 -D > "$key"
unset CRED_P8_BASE64
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID "$CRED_KEY_ID" -authenticationKeyIssuerID "$CRED_ISSUER_ID")
build=$(date -u +%s)
echo "CRED internal build $build"
xcodebuild -project CRED.xcodeproj -scheme CRED -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$folder/CRED.xcarchive" \
  "${auth[@]}" CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$CRED_TEAM_ID" \
  PRODUCT_BUNDLE_IDENTIFIER="$CRED_BUNDLE_ID" CURRENT_PROJECT_VERSION="$build" archive
plist="$folder/ExportOptions.plist"
plutil -create xml1 "$plist"
plutil -insert teamID -string "$CRED_TEAM_ID" "$plist"
plutil -insert method -string app-store-connect "$plist"
plutil -insert destination -string upload "$plist"
plutil -insert signingStyle -string automatic "$plist"
plutil -insert testFlightInternalTestingOnly -bool YES "$plist"
plutil -insert manageAppVersionAndBuildNumber -bool NO "$plist"
xcodebuild -exportArchive -archivePath "$folder/CRED.xcarchive" \
  -exportPath "$folder/out" -exportOptionsPlist "$plist" "${auth[@]}"
