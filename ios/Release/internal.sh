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
unset CRED_KEY CRED_CERT CRED_PROFILE CRED_CERT_PASSWORD
node Release/status.mjs "$key" com.profixiq.cred 53.1
