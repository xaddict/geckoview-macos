#!/bin/sh
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
"$HERE/../build-lib.sh"
B=$HERE/../build
XUL=$ROOT/firefox/obj-macos/dist/bin/XUL
clang -Wall -Wextra -framework CoreFoundation -I "$B/support" -L "$B" -lGeckoView \
  -Wl,-rpath,@executable_path "$XUL" -o "$B/GeckoViewCExample" "$HERE/main.c"
"$ROOT/tools/make_bundle.sh" GeckoViewCExample "$B/GeckoViewCExample" "$B/libGeckoView.dylib"
