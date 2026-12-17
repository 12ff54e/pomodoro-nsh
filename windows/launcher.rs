#![windows_subsystem = "windows"]

use std::{env, io, process::Command};
use zip::ZipArchive;

const BUNDLE: &[u8] = include_bytes!(env!("POMODORO_BUNDLE", "Build with .\\build.ps1"));

fn run(verify: bool) -> Result<i32, Box<dyn std::error::Error>> {
    let executable = env::current_exe()?;
    let folder = executable.parent().ok_or("Missing application folder")?;
    // Each instance owns its runtime. Keep it alive until the Flutter process exits.
    let runtime = tempfile::Builder::new().prefix("pomodoro-").tempdir()?;
    let mut bundle = ZipArchive::new(io::Cursor::new(BUNDLE))?;
    bundle.extract(runtime.path())?;
    if verify {
        for file in [
            "pomodoro.exe",
            "flutter_windows.dll",
            "data/app.so",
            "data/icudtl.dat",
            "data/flutter_assets/AssetManifest.bin",
            "LICENSE",
        ] {
            let path = runtime.path().join(file);
            if !path.is_file() || path.metadata()?.len() == 0 {
                return Err(format!("Missing or empty {file}").into());
            }
        }
        return Ok(0);
    }
    let status = Command::new(runtime.path().join("pomodoro.exe"))
        .current_dir(runtime.path())
        .env("POMODORO_DATA_DIR", folder)
        .args(env::args_os().skip(1))
        .status()?;
    Ok(status.code().unwrap_or(1))
}

fn main() {
    let verify = env::args_os().nth(1).is_some_and(|arg| arg == "--verify");
    let code = match run(verify) {
        Ok(code) => code,
        Err(error) => {
            if verify || env::var_os("POMODORO_TEST_MODE").is_some() {
                eprintln!("{error}");
                std::process::exit(1);
            }
            let message = format!("Could not start Pomodoro.\n\n{error}\0");
            let text: Vec<u16> = message.encode_utf16().collect();
            let title: Vec<u16> = "Pomodoro\0".encode_utf16().collect();
            #[link(name = "user32")]
            extern "system" {
                fn MessageBoxW(
                    window: isize,
                    text: *const u16,
                    title: *const u16,
                    flags: u32,
                ) -> i32;
            }
            // SAFETY: Both strings are NUL-terminated and live for the duration of the call.
            unsafe { MessageBoxW(0, text.as_ptr(), title.as_ptr(), 0x10) };
            1
        }
    };
    std::process::exit(code);
}
