#!/bin/sh
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
"$HERE/../build-lib.sh"
export PATH="$HOME/.cargo/bin:$PATH"
(cd "$HERE" && cargo build --release 2>&1)
B=$HERE/../build
"$ROOT/tools/make_bundle.sh" GeckoViewRustExample "$HERE/target/release/gecko-view-example" "$B/libGeckoView.dylib"
