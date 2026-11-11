#!/bin/sh
# Run the embedding host from a normal (unsandboxed) terminal; log goes to firefox/artifacts/host2-run.log
TOP=$(cd "$(dirname "$0")/.." && pwd)/firefox
A=$TOP/obj-macos/dist/GeckoViewHost.app/Contents
P=$(mktemp -d)
cat > $P/t.html <<'HTML'
<body style="margin:0"><h1 style="font:48px sans-serif;color:#c00">hello from GeckoView on macOS</h1><p style="font:24px sans-serif">If you can read this, the embedded NSView is painting.</p></body>
HTML
MOZ_CRASHREPORTER_DISABLE=1 GV_PAGE=file://$P/t.html GV_APP_INI=$A/Resources/application.ini \
  "$A/MacOS/gvhost2" --no-remote --profile $P/prof > $TOP/artifacts/host2-run.log 2>&1
