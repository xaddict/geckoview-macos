# gecko-view

Safe Rust bindings over the GeckoView for macOS C ABI (`gecko_view.h`): `run`, `main_after` and `Session`
(open, load, navigate, callbacks, default AppKit dialogs, click, snapshot).

The crate links `libGeckoView.dylib` and needs the Gecko runtime at run time, so it cannot ship the engine
itself (about 300 MB). Get the runtime package (`tools/package.sh` in the repository) and:

1. `export GECKOVIEW_PREFIX=/path/to/GeckoView-<version>-macos-arm64` while building.
2. In your binary's `build.rs`, link the engine and let the executable find it next to itself:
   ```rust
   fn main() {
       let prefix = std::env::var("GECKOVIEW_PREFIX").unwrap();
       println!("cargo:rustc-link-arg={prefix}/runtime/Contents/MacOS/XUL");
       println!("cargo:rustc-link-arg=-Wl,-rpath,@executable_path");
   }
   ```
3. Put the binary in `MyApp.app/Contents/MacOS`, then run `$GECKOVIEW_PREFIX/bin/embed.sh MyApp.app` and
   `$GECKOVIEW_PREFIX/bin/sign.sh MyApp.app`.

See `examples/rust` in the repository. All calls must be made from the main thread, inside `run`.
