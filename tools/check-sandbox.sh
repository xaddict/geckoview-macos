#!/bin/sh
# Checks that an app's web content processes run sandboxed:  check-sandbox.sh <App.app> [seconds to wait]
# Starts the app on a blank page with a throw-away profile, looks for `-sbLevel N` (N > 0) on its content process
# (`-isForBrowser`) and stops the app again. Exit 0 = sandboxed, 1 = not. Needs a desktop session (the app opens a window).
set -e
APP=${1:?usage: check-sandbox.sh <App.app> [seconds]}
WAIT=${2:-15}
EXE=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$APP/Contents/Info.plist")
D=$(mktemp -d)
trap '{ kill "$PID"; wait "$PID"; } 2>/dev/null; rm -rf "$D"' EXIT
GV_URL=about:blank GV_BROWSER_DIR=$D MOZ_CRASHREPORTER_DISABLE=1 "$APP/Contents/MacOS/$EXE" --no-remote --profile "$D/profile" >"$D/log" 2>&1 &
PID=$!
sleep "$WAIT"
kill -0 "$PID" 2>/dev/null || { echo "FAILED: the app exited early (see crash reports); log tail:" >&2; tail -3 "$D/log" >&2; exit 1; }
LEVEL=$(ps -axo ppid,args | awk -v p="$PID" '$1 == p && /-isForBrowser/' | grep -o -e '-sbLevel [0-9]*' | head -1 | cut -d' ' -f2)
if [ -n "$LEVEL" ] && [ "$LEVEL" -gt 0 ]; then
  echo "ok: content process sandbox level $LEVEL"
else
  echo "FAILED: content process is not sandboxed (no -sbLevel); check security.sandbox.content.level" >&2
  exit 1
fi
