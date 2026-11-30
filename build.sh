#!/bin/bash
# Builds a release binary and symlinks it as ~/.local/bin/timelog.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
mkdir -p "$HOME/.local/bin"
ln -sfn "$PWD/.build/release/timelog" "$HOME/.local/bin/timelog"
echo "built .build/release/timelog -> ~/.local/bin/timelog"
