#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
missing=0
for name in CRED_CERT CRED_CERT_PASSWORD CRED_PROFILE CRED_KEY_ID CRED_ISSUER_ID CRED_KEY; do
  if [[ -z "${!name:-}" ]]; then echo "::error::Missing signing input $name"; missing=1; fi
done
[[ $missing == 0 ]] || exit 1
[[ "$CRED_KEY_ID" =~ ^[A-Z0-9]{10}$ && "$CRED_ISSUER_ID" =~ ^[0-9A-Fa-f-]{36}$ ]] || { echo "::error::Check API key ID and issuer ID"; exit 1; }
folder=$(mktemp -d)
chain="$folder/cred.keychain-db"
installed=""
cleanup() {
  if [[ -n "$installed" ]]; then rm -f "$installed"; fi
  security delete-keychain "$chain" >/dev/null 2>&1 || true
  rm -rf "$folder"
}
trap cleanup EXIT
key="$folder/AuthKey_$CRED_KEY_ID.p8"
if [[ "$CRED_KEY" == *"BEGIN PRIVATE KEY"* ]]; then
  printf '%s\n' "$CRED_KEY" > "$key"
else
  printf '%s' "$CRED_KEY" | base64 -D > "$key"
fi
openssl pkey -in "$key" -noout || { echo "::error::Invalid API key file"; exit 1; }
printf '%s' "$CRED_CERT" | base64 -D > "$folder/cert.p12"
printf '%s' "$CRED_PROFILE" | base64 -D > "$folder/cred.mobileprovision"
unset CRED_CERT CRED_PROFILE CRED_KEY
security cms -D -i "$folder/cred.mobileprovision" > "$folder/profile.plist"
profile() { /usr/libexec/PlistBuddy -c "Print :$1" "$folder/profile.plist"; }
bundle=com.profixiq.cred
team=$(profile TeamIdentifier:0)
uuid=$(profile UUID)
[[ "$uuid" =~ ^[A-Fa-f0-9-]{36}$ && "$(profile Entitlements:application-identifier)" == *."$bundle" && "$(profile Entitlements:get-task-allow)" == false ]] || { echo "::error::Expected an App Store profile for CRED"; exit 1; }
build="${GITHUB_RUN_NUMBER}.${GITHUB_RUN_ATTEMPT}"
echo "CRED internal build $build"
ssl="$(brew --prefix openssl@3)/bin/openssl"
auth=(-authenticationKeyPath "$key" -authenticationKeyID "$CRED_KEY_ID" -authenticationKeyIssuerID "$CRED_ISSUER_ID")
if "$ssl" pkcs12 -legacy -in "$folder/cert.p12" -passin env:CRED_CERT_PASSWORD -noout 2>/dev/null; then
  signing=manual
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles"
if [[ ! -e "$profiles/$uuid.mobileprovision" ]]; then
  installed="$profiles/$uuid.mobileprovision"
  cp "$folder/cred.mobileprovision" "$installed"
fi
pass=$(openssl rand -hex 24)
security create-keychain -p "$pass" "$chain"
security set-keychain-settings -lut 2700 "$chain"
security unlock-keychain -p "$pass" "$chain"
if ! security import "$folder/cert.p12" -k "$chain" -P "$CRED_CERT_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security; then
  # Verify the supplied P12 with OpenSSL 3. Repackage in Keychain-compatible
  # format only after the original password and integrity check succeed.
  ssl="$(brew --prefix openssl@3)/bin/openssl"
  if ! "$ssl" pkcs12 -legacy -in "$folder/cert.p12" -passin env:CRED_CERT_PASSWORD -noout; then
    echo "::error::OpenSSL could not verify BUILD_CERTIFICATE_BASE64 with P12_PASSWORD"
    exit 1
  fi
  export TEMP_CERT_PASS="$pass"
  "$ssl" pkcs12 -legacy -in "$folder/cert.p12" -passin env:CRED_CERT_PASSWORD -noenc |
    "$ssl" pkcs12 -export -legacy -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 \
      -passout env:TEMP_CERT_PASS -out "$folder/apple.p12"
  unset TEMP_CERT_PASS
  security import "$folder/apple.p12" -k "$chain" -P "$pass" -T /usr/bin/codesign -T /usr/bin/security
fi
unset CRED_CERT_PASSWORD
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$chain" >/dev/null
security list-keychains -d user -s "$chain" "$HOME/Library/Keychains/login.keychain-db"
xcodebuild -project CRED.xcodeproj -scheme CRED -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$folder/CRED.xcarchive" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution" DEVELOPMENT_TEAM="$team" \
  PROVISIONING_PROFILE_SPECIFIER="$uuid" PRODUCT_BUNDLE_IDENTIFIER="$bundle" CURRENT_PROJECT_VERSION="$build" archive
else
  echo "Local certificate unavailable. Requesting Apple cloud signing for CRED at export."
  signing=automatic
  unset CRED_CERT_PASSWORD
  rm -f "$folder/cert.p12"
  xcodebuild -project CRED.xcodeproj -scheme CRED -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$folder/CRED.xcarchive" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$team" \
    PRODUCT_BUNDLE_IDENTIFIER="$bundle" CURRENT_PROJECT_VERSION="$build" archive
  auth+=(-allowProvisioningUpdates)
fi
# Match ProFixIQ's static Voice A packaging: never ship redundant framework shells.
app="$folder/CRED.xcarchive/Products/Applications/CRED.app"
for framework in SherpaOnnxC onnxruntime; do
  bundlePath="$app/Frameworks/$framework.framework"
  [[ -d "$bundlePath" ]] || continue
  while IFS= read -r -d '' executable; do
    [[ "$executable" != "$bundlePath/"* ]] || continue
    if ! file -b "$executable" | grep -q 'Mach-O'; then continue; fi
    loads="$(xcrun otool -L "$executable")"
    if grep -Fq "/$framework.framework/$framework " <<< "$loads"; then
      echo "::error::Refusing to strip dynamically loaded framework $framework"
      exit 1
    fi
  done < <(find "$app" -type f -print0)
  rm -rf "$bundlePath"
  echo "Removed redundant statically linked framework shell: $framework"
done
if [[ "$signing" == manual ]]; then
  identity="$(security find-identity -v -p codesigning "$chain" | awk 'NR==1 {print $2}')"
  [[ "$identity" =~ ^[A-Fa-f0-9]{40}$ ]]
  codesign --force --sign "$identity" --keychain "$chain" \
    --preserve-metadata=identifier,entitlements,requirements,flags --generate-entitlement-der "$app"
  codesign --verify --deep --strict "$app"
fi
# Automatic signing fallback signs the cleaned unsigned archive during export.
for modelFile in model.onnx voices.bin tokens.txt lexicon-us-en.txt lexicon-zh.txt; do
  [[ -s "$app/VoiceAModel/$modelFile" ]] || { echo "::error::Missing Voice A model file $modelFile"; exit 1; }
done
# Verify the signed product, including the automatic signing fallback.
appInfo="$folder/CRED.xcarchive/Products/Applications/CRED.app/Info.plist"
sdkName=$(plutil -extract DTSDKName raw "$appInfo")
minimum=$(plutil -extract MinimumOSVersion raw "$appInfo")
echo "CRED archive SDK: $sdkName, minimum iOS: $minimum"
expectedMinimum=$(sed -nE 's/^[[:space:]]+iOS: "([0-9]+\.[0-9]+)"[[:space:]]*$/\1/p' project.yml)
[[ "$expectedMinimum" =~ ^[0-9]+\.[0-9]+$ ]] || {
  echo "::error::Cannot determine configured iOS deployment target"
  exit 1
}
[[ "$sdkName" == iphoneos27.* && "$minimum" == "$expectedMinimum" ]] || {
  echo "::error::Unexpected SDK or minimum supported iOS version"
  exit 1
}
if [[ "$(plutil -extract ITSAppUsesNonExemptEncryption raw -expect bool "$appInfo")" != false ]]; then
  echo "::error::Missing or unexpected CRED encryption declaration"
  exit 1
fi
echo "Verified CRED archive encryption declaration"
plist="$folder/ExportOptions.plist"
plutil -create xml1 "$plist"
plutil -insert teamID -string "$team" "$plist"
plutil -insert method -string app-store-connect "$plist"
plutil -insert destination -string upload "$plist"
plutil -insert signingStyle -string "$signing" "$plist"
if [[ "$signing" == manual ]]; then
plutil -insert signingCertificate -string "Apple Distribution" "$plist"
plutil -insert provisioningProfiles -json "{\"$bundle\":\"$uuid\"}" "$plist"
fi
plutil -insert testFlightInternalTestingOnly -bool YES "$plist"
plutil -insert manageAppVersionAndBuildNumber -bool NO "$plist"
xcodebuild -exportArchive -archivePath "$folder/CRED.xcarchive" \
  -exportPath "$folder/out" -exportOptionsPlist "$plist" \
  "${auth[@]}"
echo "CRED $build uploaded to Apple"
node Release/status.mjs "$key" "$bundle" "$build" || echo "::warning::Upload finished. Verify processing in App Store Connect."
