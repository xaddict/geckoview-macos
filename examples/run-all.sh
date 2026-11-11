#!/bin/sh
# Runs one URL in every example (sequentially, they share the CPU) and saves a snapshot of each:
#   run-all.sh <url> <outdir> [click-x,click-y] [click-after-seconds] [snapshot-after-seconds]
# Needs the examples to be built (examples/*/build.sh). Outputs <outdir>/<example>.png and <example>.log.
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
URL=${1:?usage: run-all.sh url outdir [x,y] [click-after] [snapshot-after]}
OUT=$(mkdir -p "${2:?}" && cd "$2" && pwd)
CLICK=${3:-}; CLICK_AFTER=${4:-6}; SNAP_AFTER=${5:-10}
D=$ROOT/firefox/obj-macos/dist
PY=$D/GeckoViewPythonExample.app/Contents

# The SwiftUI example has a toolbar above the page, so its page view is shorter: SWIFTUI_CLICK overrides the click there.
run() {  # run <name> <command...>
  name=$1; shift
  click=$CLICK
  [ "$name" = swiftui ] && [ -n "$SWIFTUI_CLICK" ] && click=$SWIFTUI_CLICK
  env GV_URL="$URL" ${click:+GV_CLICK_AT=$click} GV_CLICK_AFTER=$CLICK_AFTER GV_SNAPSHOT="$OUT/$name.png" \
    GV_SNAPSHOT_AFTER=$SNAP_AFTER MOZ_CRASHREPORTER_DISABLE=1 \
    "$@" --no-remote --profile "$(mktemp -d)" > "$OUT/$name.log" 2>&1
  echo "$name: exit=$? $(grep -o 'snapshot [a-zA-Z]*' "$OUT/$name.log" | head -1)"
  pkill -f "obj-macos/dist/GeckoView" 2>/dev/null || true
  sleep 2
}

run swift   "$D/GeckoViewExample.app/Contents/MacOS/GeckoViewExample"
run swiftui "$D/GeckoViewSwiftUIExample.app/Contents/MacOS/GeckoViewSwiftUIExample"
run c       "$D/GeckoViewCExample.app/Contents/MacOS/GeckoViewCExample"
run rust    "$D/GeckoViewRustExample.app/Contents/MacOS/gecko-view-example"
run python  "$PY/MacOS/gv-python" "$PY/Resources/python/main.py"
