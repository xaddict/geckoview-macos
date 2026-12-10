# AGENTS.md

macOS port of Mozilla's GeckoView. `firefox/` is an untracked, git-ignored clone; **our changes to it live only in
`patches/firefox-geckoview-macos.patch`** (base commit in `patches/BASE_COMMIT`). Never commit `firefox/`, `dist/` or build output.
Background: `README.md` (usage, changelog), `docs/PLAN.md` (status).

## Rules
- Edit Firefox files in `firefox/`, then run `tools/make-patch.sh`. The patch is the source of truth; a change that is not in it is lost.
- No absolute or user-specific paths in scripts or docs; derive from the script's own location (`$HERE`/`$ROOT`).
- After every step: update `README.md` (and its changelog, newest first), `readme-simplified.md`, `docs/PLAN.md`, and regenerate the patch.
- Commits: signed (never bypass signing; if the 1Password agent is locked, stop and ask), short message, **no "Co-authored-by"/attribution lines**.
- Do not publish anything (crates.io, PyPI, releases) unless asked.
- Anything that touches AppKit before `GeckoRuntime.main` breaks Gecko's `NSApplication` subclass; create UI in `GeckoRuntime.onReady`.

## Setup (fresh checkout)
`tools/setup.sh` clones Firefox at `patches/BASE_COMMIT` and applies the patch. `tools/mach.sh` wraps `./mach` with the right mozconfig
(`patches/mozconfig.macos`, objdir `firefox/obj-macos`). If `python3` is a mise shim with no version set, call the real interpreter
explicitly (e.g. `$HOME/.local/share/mise/installs/python/<ver>/bin/python3`); the Python wheel/bindings need a *shared-libpython* build.

## Rebasing onto a newer Firefox
1. `tools/rebase.sh [sha|branch|tag]` (default `main`). It saves the old patch, base and the upstream drift diff in
   `patches/previous/<old12>/`, resets `firefox/`, and re-applies with `git apply --3way`.
2. Conflicts are left as markers in `firefox/`; resolve them. Read `patches/previous/<old12>/upstream-drift-*.diff`: it shows upstream changes
   in the paths our code is copied from (`mobile/ios`, `widget/uikit`, `mobile/shared`, `widget/cocoa`). Port relevant changes by hand.
3. `tools/make-patch.sh`, then build (below). Expect ~13 min for a full rebuild. If the build stops with "The CLOBBER file has been updated",
   run `tools/mach.sh clobber` (deletes build output; regenerable) and build again. If `mach` fails to create its virtualenvs because the mise
   `uv` shim has no version, put a real `uv` first on `PATH` (e.g. `$HOME/.local/share/mise/installs/uv/<ver>/*/`) and delete the broken
   `~/.mozbuild/srcdirs/firefox-*/_virtualenvs` first. `mach` output is trimmed for agents; the full log path is printed at the top.
4. Fix build breaks in the patch, not in generated files. Re-run `tools/make-patch.sh` after every edit in `firefox/`.
5. Verify (below), update README changelog + `patches/BASE_COMMIT`, commit patch and docs separately.
To go back: `tools/rebase.sh <old-base>`, then apply `patches/previous/<old12>/firefox-geckoview-macos.patch`.

## Building
- Engine: `tools/mach.sh build` (incremental; first build is long). Output: `firefox/obj-macos/dist/`.
- Examples: each has `examples/<name>/build.sh` (swift, swiftui, c, rust, python, browser); they share `examples/build-lib.sh`, which builds
  `libGeckoView.dylib` (the Swift API in `firefox/mobile/macos/GeckoView/`). Apps land in `firefox/obj-macos/dist/*.app`.
- Rebuild the examples after every engine or Swift API change; `examples/run-all.sh` runs them.

## Verifying
- Examples save a snapshot: `GV_SNAPSHOT=out.png` (+ `GV_SNAPSHOT_AFTER`, `GV_URL`, `GV_SIZE`); run the binary with `--no-remote --profile <fresh dir>`.
- Browser example hooks: `GV_SELFTEST=1`, `GV_HOVER_AT=x,y`, `GV_LOG_EVENTS=1`, `GV_BROWSER_DIR=<dir>`.
- `tools/check-sandbox.sh <App.app>` confirms the content process is sandboxed (`-sbLevel` > 0). `GV_ORIGIN=x,y` places example windows on another display; GUI tests take over the desktop, so run them only when the user says so, and on the display they name.
- **GUI tests need an unlocked, awake desktop** (`caffeinate -dimsu`). On a locked screen injected events fail and signing fails; that is not a regression.
- Check at least: all examples render the test page, link hover + status bar, Cmd+Q quits, browser self-test, and the package tests below.

## Packaging
1. `tools/package.sh` builds a self-contained runtime in `dist/GeckoView-<date>-<sha>-macos-arm64` (+ `.tar.gz`). Not a `.framework`: Gecko resolves
   helpers from the executable's bundle, so the runtime is merged into the host app (`tools/embed.sh`).
2. Wheel: `<shared-python> tools/make-wheel.py` (rebuild it after every package; a stale wheel fails `test-wheel.sh`).
3. Tests (each builds a consumer from the package alone): `tools/test-package.sh`, `test-swiftpm.sh`, `test-rust-crate.sh`,
   `PYTHON=<shared-python> tools/test-wheel.sh`.
4. Signing: `tools/sign.sh` (hardened runtime, `tools/entitlements/`). Notarization (`xcrun notarytool submit --wait`, `xcrun stapler staple`,
   Gatekeeper check on a second Mac) is not done yet.
