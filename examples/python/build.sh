#!/bin/sh
# Needs a Python with a shared libpython (e.g. the mise/pyenv --enable-shared builds);
# select it with PYTHON=/path/to/python3.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
"$HERE/../build-lib.sh"
B=$HERE/../build
PY=${PYTHON:-$(command -v python3)}
eval "$("$PY" - <<'PYEOF'
import sysconfig, os
print(f'PYTHON_HOME={sysconfig.get_config_var("prefix")}')
print(f'LIBPYTHON={os.path.join(sysconfig.get_config_var("LIBDIR"), sysconfig.get_config_var("LDLIBRARY"))}')
PYEOF
)"
clang -DPYTHON_HOME="\"$PYTHON_HOME\"" -DLIBPYTHON="\"$LIBPYTHON\"" \
  "$HERE/../../bindings/python/launcher.c" -o "$B/gv-python"
# make_bundle.sh creates a fresh bundle, so the Python sources are copied in afterwards.
"$ROOT/tools/make_bundle.sh" GeckoViewPythonExample "$B/gv-python" "$B/libGeckoView.dylib"
APP=$ROOT/firefox/obj-macos/dist/GeckoViewPythonExample.app/Contents
mkdir -p "$APP/Resources/python"
cp -R "$HERE/../../bindings/python/geckoview" "$APP/Resources/python/"
cp "$HERE/main.py" "$APP/Resources/python/main.py"
