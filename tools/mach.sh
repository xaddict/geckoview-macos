#!/bin/sh
# Runs firefox/mach for the mobile/macos application:  tools/mach.sh build | configure | bootstrap ...
# mach needs Python >= 3.10 (macOS ships 3.9); point PYTHON at one if python3 is older.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
PYTHON=${PYTHON:-python3}
"$PYTHON" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' || {
  echo "mach needs Python >= 3.10; set PYTHON=/path/to/python3 (found: $("$PYTHON" -V 2>&1))" >&2
  exit 1
}
export PATH="$HOME/.cargo/bin:$HOME/.mozbuild/bin:$PATH"
export MOZCONFIG=$ROOT/firefox/mozconfig.macos
cd "$ROOT/firefox"
exec "$PYTHON" ./mach "$@"
