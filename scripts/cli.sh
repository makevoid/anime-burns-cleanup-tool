#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product anime-burns-cleanup-tool
bin_dir="$(swift build -c release --show-bin-path)"
exec "$bin_dir/anime-burns-cleanup-tool" "$@"
