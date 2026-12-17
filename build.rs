fn main() {
    #[cfg(feature = "desktop")]
    {
        println!("cargo:rerun-if-env-changed=POMODORO_SMOKE_BUILD");
        println!("cargo:rerun-if-changed=test/smoke.dart");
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
    }
    #[cfg(all(windows, any(feature = "desktop", feature = "portable")))]
    {
        println!("cargo:rerun-if-env-changed=POMODORO_VERSION");
        println!("cargo:rerun-if-changed=resources/pomodoro.ico");
        let version = std::env::var("POMODORO_VERSION")
            .unwrap_or_else(|_| env!("CARGO_PKG_VERSION").to_owned());
        let mut parts = version
            .split('.')
            .map(|part| part.parse::<u16>().expect("version number"));
        let [major, minor, patch] =
            std::array::from_fn(|_| u64::from(parts.next().expect("major.minor.patch")));
        assert!(parts.next().is_none(), "expected major.minor.patch");
        let value = major << 48 | minor << 32 | patch << 16;
        winresource::WindowsResource::new()
            .set_icon("resources/pomodoro.ico")
            .set("FileDescription", "Pomodoro")
            .set("ProductName", "Pomodoro")
            .set("ProductVersion", &version)
            .set("FileVersion", &version)
            .set_version_info(winresource::VersionInfo::PRODUCTVERSION, value)
            .set_version_info(winresource::VersionInfo::FILEVERSION, value)
            .compile()
            .expect("Windows resources");
    }
}
