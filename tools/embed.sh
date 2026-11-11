#!/bin/sh
# Installs the Gecko runtime into a host app bundle:  embed.sh <Host.app>
# The host app must already contain its executable in Contents/MacOS, linked against
# lib/libGeckoView.dylib with an @executable_path rpath (see README). Gecko finds its helpers and
# resources relative to that executable, so everything is merged into the host's own bundle.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(cd "$HERE/.." && pwd)
APP=${1:?usage: embed.sh Host.app}
[ -d "$APP/Contents/MacOS" ] || { echo "$APP has no Contents/MacOS; create the app bundle first" >&2; exit 1; }
mkdir -p "$APP/Contents/Resources"
rsync -a "$PKG/runtime/Contents/MacOS/" "$APP/Contents/MacOS/"
rsync -a "$PKG/runtime/Contents/Resources/" "$APP/Contents/Resources/"
cp "$PKG/lib/libGeckoView.dylib" "$APP/Contents/MacOS/"
echo "embedded Gecko runtime into $APP"
