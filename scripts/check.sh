#!/usr/bin/env bash
# Self-test: the idle counter, wrong passwords and failed Touch ID in the last N minutes (default 10).
# Extra flags go to the app: --notify sends a sample alert, --devices 30 prints what gets plugged in.
#   ./scripts/check.sh            ./scripts/check.sh 1 --notify
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d "build/Lock Guard.app" ]] || ./scripts/bundle.sh
"build/Lock Guard.app/Contents/MacOS/Lock Guard" check "${@:-10}"
