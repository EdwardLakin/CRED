#!/bin/bash
set -eu
# Standalone group verification only. No app build or upload on this branch.
node --check ios/Release/status.mjs
bash -n ios/Release/internal.sh
