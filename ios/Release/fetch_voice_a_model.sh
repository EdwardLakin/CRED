#!/usr/bin/env bash
set -euo pipefail
: "${RUNNER_TEMP:?}"
model=kokoro-multi-lang-v1_0
archive="$RUNNER_TEMP/$model.tar.bz2"
output=Generated/VoiceAModel
mkdir -p "$output"
curl -fLsS --retry 3 --connect-timeout 15 --max-time 300 \
  "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/$model.tar.bz2" -o "$archive"
# Official release asset 946910198 (2026-12-26). Its README confirms speaker
# IDs 0 through 52 remain unchanged, including Voice A (af_heart, ID 3).
# Verify the published SHA-256 against the independently retrieved archive.
printf '%s  %s\n' '554078e536e7f426be00f3bda601307dbc26b3baa3607af962abe61fe167c25c' "$archive" | shasum -a 256 -c -
python3 - "$archive" "$output" "$model" <<'PYTHON'
from pathlib import Path
import shutil
import sys
import tarfile

archive, output, name = sys.argv[1:]
files = {
    "model.onnx": (250_000_000, 400_000_000),
    "voices.bin": (20_000_000, 35_000_000),
    "tokens.txt": (200, 10_000),
    "lexicon-us-en.txt": (1_000_000, 10_000_000),
    "lexicon-zh.txt": (1_000_000, 10_000_000),
    "LICENSE": (100, 50_000),
}
with tarfile.open(archive, "r:bz2") as model:
    for basename, (low, high) in files.items():
        matches = [item for item in model.getmembers() if item.name.lstrip("./") == f"{name}/{basename}"]
        assert len(matches) == 1, basename
        member = matches[0]
        assert member.isfile() and low < member.size < high, basename
        with model.extractfile(member) as source, (Path(output) / basename).open("wb") as destination:
            shutil.copyfileobj(source, destination)
PYTHON
rm -f "$archive"
curl -fLsS --retry 3 "https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/38016c6e0622e90bf417c35e8b47e0eb805af417/LICENSE" -o "$output/Sherpa-ONNX-LICENSE.txt"
