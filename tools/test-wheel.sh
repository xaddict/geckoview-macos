#!/bin/sh
# Installs the geckoview wheel into a fresh venv and runs the Python example through `geckoview-run`;
# checks that a snapshot of the test page was written. Needs a Python with a shared libpython (PYTHON=...).
#   test-wheel.sh [dist/geckoview-*.whl]
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
WHEEL=${1:-$(ls -t "$ROOT"/dist/geckoview-*.whl | head -1)}
PY=${PYTHON:-$(command -v python3)}
T=$(mktemp -d)
"$PY" -m venv "$T/venv"
"$T/venv/bin/pip" install -q "$WHEEL" 2>&1 | grep -v notice || true
cp "$ROOT/examples/python/main.py" "$T/main.py"
SITE=$("$T/venv/bin/python" -c "import sysconfig; print(sysconfig.get_path('purelib'))")
cd "$T"
GV_URL=file://$SITE/geckoview/_app/GeckoView.app/Contents/Resources/test-page.html GV_SNAPSHOT=$T/shot.png MOZ_CRASHREPORTER_DISABLE=1 timeout 90 "$T/venv/bin/geckoview-run" main.py --no-remote --profile "$T/profile" > run.log 2>&1 \
  || { echo "FAILED: exit $?; log $T/run.log" >&2; tail -8 run.log >&2; exit 1; }
grep -a '^\[python\]' run.log | sed 's#file://[^ ]*/#file://.../#'
[ -s shot.png ] || { echo "FAILED: no snapshot" >&2; exit 1; }
echo "ok: wheel works; snapshot $T/shot.png"
