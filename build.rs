fn main() {
    #[cfg(feature = "desktop")]
    {
        println!("cargo:rerun-if-env-changed=POMODORO_SMOKE_BUILD");
        println!("cargo:rerun-if-changed=test/smoke.dart");
        println!("cargo:rerun-if-changed=resources/pomodoro.ico");
        let smoke = std::env::var("POMODORO_SMOKE_BUILD").as_deref() == Ok("1");
        let entry = if smoke {
            "test/smoke.dart"
        } else {
            "lib/main.dart"
        };
        // NativeShell uses remove_file for an old directory symlink when
        // alternating cargo build and clippy. Windows needs remove_dir.
        #[cfg(windows)]
        {
            let out = std::path::PathBuf::from(std::env::var_os("OUT_DIR").unwrap());
            let link = out.ancestors().nth(3).unwrap().join("native_assets");
            if link.is_symlink() {
                std::fs::remove_dir(link).expect("unlink previous native assets");
            }
        }
        nativeshell_build::Flutter::build(nativeshell_build::FlutterOptions {
            target_file: std::path::Path::new(entry),
            ..Default::default()
        })
        .expect("Flutter build");
        #[cfg(windows)]
        winresource::WindowsResource::new()
            .set_icon("resources/pomodoro.ico")
            .compile()
            .expect("Windows icon");
    }
}
