#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product anime-burns-cleanup-tool
bin_dir="$(swift build -c release --show-bin-path)"
for source in tmp/demo-sources/*.mp4; do
  [ -f "$source" ] || continue
  name="$(basename "$source" .mp4)"
  "$bin_dir/anime-burns-cleanup-tool" demo "$source" "artifacts/$name" "$@"
done
