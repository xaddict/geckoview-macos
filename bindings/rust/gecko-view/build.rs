// Links libGeckoView.dylib from the runtime package (tools/package.sh): set GECKOVIEW_PREFIX to the
// package directory, or GECKOVIEW_LIB_DIR to the directory holding the dylib.
use std::path::PathBuf;

fn main() {
    println!("cargo:rerun-if-env-changed=GECKOVIEW_PREFIX");
    println!("cargo:rerun-if-env-changed=GECKOVIEW_LIB_DIR");
    let dir = std::env::var_os("GECKOVIEW_LIB_DIR")
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("GECKOVIEW_PREFIX").map(|p| PathBuf::from(p).join("lib")))
        .or_else(|| {
            // In-repo development build.
            let dev = PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").unwrap()).join("../../../examples/build");
            dev.join("libGeckoView.dylib").exists().then_some(dev)
        })
        .unwrap_or_else(|| {
            panic!("libGeckoView.dylib not found: set GECKOVIEW_PREFIX to the unpacked GeckoView runtime package")
        });
    println!("cargo:rustc-link-search=native={}", dir.display());
    println!("cargo:rustc-link-lib=dylib=GeckoView");
}
