//! GPUI imports `TaskDialogIndirect`, which only version 6 of the common controls of Windows has. `agentica.exe` does not ask
//! for that version, so the library does it for itself, with the manifest 2: without it Windows does not load the library.

fn main() {
    println!("cargo::rerun-if-changed=build.rs");
    if std::env::var("CARGO_CFG_TARGET_ENV").is_ok_and(|env| env == "msvc") {
        println!("cargo::rustc-link-arg-cdylib=/MANIFEST:EMBED,ID=2");
        println!(
            "cargo::rustc-link-arg-cdylib=/MANIFESTDEPENDENCY:type='win32' name='Microsoft.Windows.Common-Controls' \
             version='6.0.0.0' processorArchitecture='*' publicKeyToken='6595b64144ccf1df' language='*'"
        );
    }
}
