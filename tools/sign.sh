#!/bin/sh
# Signs a host app that has the Gecko runtime embedded, inside-out, with the hardened runtime and
# the entitlements Gecko needs (JIT in the host and content processes, library validation off).
#   sign.sh <Host.app> [identity]
# identity "-" (default) is an ad-hoc signature: enough to run locally and to test the entitlements.
# For distribution pass a "Developer ID Application: ..." identity, then notarize (see README).
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
if [ -d "$HERE/entitlements" ]; then ENT=$HERE/entitlements; else ENT=$HERE/../entitlements; fi
APP=${1:?usage: sign.sh Host.app [identity]}
ID=${2:--}
MACOS=$APP/Contents/MacOS
OPTS="--force"
# Set NO_HARDENED_RUNTIME=1 to sign without the hardened runtime (for diagnosing entitlement problems).
[ -n "$NO_HARDENED_RUNTIME" ] || OPTS="$OPTS --options runtime"
[ "$ID" = "-" ] || OPTS="$OPTS --timestamp"

sign() {  # sign <path> [entitlements]
  if [ -n "$2" ]; then
    codesign $OPTS --entitlements "$2" --sign "$ID" "$1"
  else
    codesign $OPTS --sign "$ID" "$1"
  fi
}

HOST_EXE=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist")

# 1. Libraries and Gecko's engine
for f in "$MACOS"/*.dylib "$MACOS/XUL"; do [ -f "$f" ] && sign "$f"; done
# 2. Helper apps, each with its own entitlements
for h in "$MACOS"/*.app; do
  [ -d "$h" ] || continue
  case $(basename "$h") in
    plugin-container.app|gpu-helper.app) e=$ENT/plugin-container.plist ;;
    media-plugin-helper.app) e=$ENT/media-plugin-helper.plist ;;
    security-module-helper.app) e=$ENT/security-module-helper.plist ;;
    *) e= ;;
  esac
  sign "$h" "$e"
done
# 3. Remaining standalone executables (everything except the host executable, which the app seal covers)
for f in "$MACOS"/*; do
  [ -f "$f" ] && [ -x "$f" ] || continue
  case $(basename "$f") in *.dylib|XUL|"$HOST_EXE") continue ;; esac
  sign "$f"
done
# 4. The app itself, with the host entitlements
sign "$APP" "$ENT/host.plist"
codesign --verify --deep --strict "$APP" && echo "signed ($ID): $APP"
