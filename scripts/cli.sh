#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product burn-inspector
bin_dir="$(swift build -c release --show-bin-path)"
exec "$bin_dir/burn-inspector" "$@"
