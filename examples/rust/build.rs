fn main() {
    // Gecko's XUL and the dylib are found next to the executable inside the bundle.
    let manifest = std::env::var("CARGO_MANIFEST_DIR").unwrap();
    let xul = std::env::var("GECKOVIEW_XUL")
        .unwrap_or_else(|_| format!("{manifest}/../../firefox/obj-macos/dist/bin/XUL"));
    println!("cargo:rustc-link-arg={xul}");
    println!("cargo:rustc-link-arg=-Wl,-rpath,@executable_path");
    println!("cargo:rerun-if-env-changed=GECKOVIEW_XUL");
}
