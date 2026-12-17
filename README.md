# Pomodoro

A timer for Windows x64 and Android, based on [Pomodoro 0.9.0](https://github.com/12ff54e/pomodoro/tree/10b23d6).
Both apps share the Rust timer and Flutter interface. Windows uses
[NativeShell](https://github.com/nativeshell/nativeshell). Android uses
Flutter’s Android embedding and calls Rust through JNI.

![Timer during a sample session](docs/timer.png)

![The same session in dock mode](docs/dock.png)

## Download and run

Choose a file from the [latest release](https://github.com/12ff54e/pomodoro-nsh/releases/latest).

- [Windows x64 EXE](https://github.com/12ff54e/pomodoro-nsh/releases/latest/download/Pomodoro-windows-x64.exe)
  — Save the file in a writable folder and open it. The EXE contains the app,
  Flutter engine, assets and license. It unpacks them into a fresh temporary
  folder on each launch and removes that folder when the app exits.
- [Windows x64 portable ZIP](https://github.com/12ff54e/pomodoro-nsh/releases/latest/download/Pomodoro-windows-x64.zip)
  — Extract the archive to a writable folder and run `pomodoro.exe`.
  Keep `flutter_windows.dll` and `data` beside it.
- [Android ARM64 APK](https://github.com/12ff54e/pomodoro-nsh/releases/latest/download/Pomodoro-android-arm64.apk)
  — Install on an ARM64 device (`arm64-v8a`) with Android 6.0 or newer.
  The runner signs the APK with its debug key. A different signing key on
  the next run can prevent an in-place update.

Both Windows downloads are unsigned and save settings and history beside
the executable you open.

On Android, if you switch apps or lock the screen, the timer catches up when you return.
It plays tones only while the app is active. If Android ends the process,
the current session ends too. Saved settings and daily totals persist.

## Use the timer

Start gives you 25 minutes of work and a 5-minute break. The timer stops
after the last part. Pause freezes the countdown, including overtime.
Next skips the current part and keeps a paused session paused. Stop resets
the timer to the first part.

- On Windows, use the arrow in the top right to dock a 360 × 72 always-on-top bar.
  Expand restores the full 420 × 520 window.
- Open Settings to create up to five sessions, each with one to ten parts
  of 1–120 minutes. When the timer is stopped, swipe the clock on Android
  or drag it with the left mouse button on Windows, including in dock mode.
  Drag left for the next session or right for the previous one. The clock
  wraps around at either end. You can also use the arrows by the session name.
- Turn on **Overtime** to keep counting past zero. Use Next to advance
  or Stop to finish. **Track** includes partial parts and overtime in the
  current session’s daily total. Paused seconds never count.
- Session edits take effect on the next run. The clipboard buttons import
  and export settings. Review imported settings and choose Save to apply.
- On Windows, both layouts use only the shortcuts in **Settings → Shortcuts**.
  Ctrl+Shift+S starts or stops and Ctrl+Shift+C advances by default.
  Pause / Resume starts unassigned. Clear a binding and save to disable it.
  Opening Settings temporarily releases the global shortcuts.
- If you import a `shortcuts` object, omitted actions stay unassigned.
  Importing sessions alone keeps your existing shortcuts.

## Keep your data

Android stores settings and history in the app’s private files directory.
Use the clipboard buttons in Settings to transfer sessions between platforms.
Android preserves shortcut settings but does not register them.

On Windows, close both apps and copy `pomodoro.json`
and `pomodoro_record.json` together from the old app folder to the new
one before first launch. Use copies so you retain the originals. The
timer uses session IDs to match records and saves both files beside
the executable. The first file stores sessions, active ID and shortcuts.
The second groups tracked seconds by date, session ID and part index.

New totals use the local calendar day. Existing date keys are preserved.
The timer writes tracked time at each elapsed minute, on transitions and
on pause, skip, stop or normal exit. Both Windows downloads exclude user data.

## Build on Windows

Use Flutter 3.29.3 (Dart 3.7.2), Rust 1.96.1 for x86_64-pc-windows-gnu
and MSYS2 MinGW-w64 GCC. Enable Windows Developer Mode for NativeShell's
symbolic links. Put Flutter and MinGW on PATH. The script also detects
a local SDK in `.tools\flutter` and MinGW in `C:\msys64\mingw64\bin`.
Both package managers pin NativeShell to the same Git revision.

Run these commands in PowerShell from this folder.

```powershell
.\build.ps1
.\dist\Pomodoro-windows-x64.exe
```

The script also creates `dist\Pomodoro-windows-x64.zip`. It embeds that
same ZIP in the EXE and checks the files by running the EXE with `--verify`.
For development, with the tools on PATH, run `flutter pub get --enforce-lockfile` followed by
`cargo run --locked`. Cargo builds the Flutter UI and starts the Rust host.

## Build for Android

Use Flutter 3.29.3, Rust 1.96.1, JDK 21 and the Android SDK command-line
tools. Set `JAVA_HOME` and `ANDROID_HOME` and put the tools on your PATH.
Run these commands from the repository root.

```sh
sdkmanager "platforms;android-35" "build-tools;35.0.0" "ndk;27.0.12077973" "cmake;3.22.1"
rustup target add aarch64-linux-android
flutter pub get --enforce-lockfile
flutter build apk --release --no-pub --target-platform android-arm64
```

The ARM64-only APK is at
`build/app/outputs/flutter-apk/app-release.apk`. Gradle compiles the Rust
timer for the selected architecture. For development on an x86-64 emulator,
run `rustup target add x86_64-linux-android` before `flutter run`.

The application ID is `com.pomodoro.nsh`. Local and CI builds use the
Android debug key so you can install them for testing. Configure your
own release signing key before distributing the app through a store.

## Releases and version numbers

Each push to `main` starts the [release workflow](https://github.com/12ff54e/pomodoro-nsh/actions/workflows/release.yml).
After both builds pass, the workflow tags the commit and publishes all
three downloads in one GitHub release. Older builds skip publication if
a newer push has reached `main`.

`scripts/version.ps1` selects a stable SemVer tag (`vMAJOR.MINOR.PATCH`).
The first release uses the version in `Cargo.toml` and `pubspec.yaml`.
After that, a new commit increments the patch number after the latest
release tag. Rerunning a released commit keeps its version and downloads.
To start a new minor or major release, raise the version in both manifests
and update `Cargo.lock` with Cargo before pushing.

Windows file properties and Android's version name use the same version.
Android's version code is `major × 1000000 + minor × 1000 + patch`.
For example, `0.10.0` maps to `0.10.0+10000` in `pubspec.yaml`.
The script accepts major up to 2099 and minor and patch up to 999 each.
For a local APK with the same automatic patch as CI, pass the script's
`Version` and `Code` to Flutter as `--build-name` and `--build-number`.

## Tests

```powershell
cargo test --locked --no-default-features
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
cargo clippy --release --locked --all-targets -- -D warnings
.\build.ps1 -Smoke
```

The Rust suite runs without Flutter and checks Android sleep and resume.
The widget tests cover the Windows layouts, phone layouts,
settings, clipboard operations and shortcut capture. The smoke test builds
`test/smoke.dart` in a separate target directory and runs a hidden native
window from the single EXE in a fresh folder. It checks data placement,
platform messages, ticks,
recording, shortcut registration and window geometry. Its test process treats
minutes as seconds and disables sounds.

## Code

- `src/lib.rs` measures elapsed time with a monotonic clock. A running
  session owns a copy of its parts so live edits cannot alter its schedule.
- `src/settings.rs` validates and migrates configuration. `src/storage.rs`
  loads records and replaces JSON files through temporary files.
- `src/main.rs` hosts NativeShell and schedules one callback at a time.
  The `pomodoro/timer` method channel carries commands and snapshots.
- `android/app/` hosts Flutter on Android. `src/android.rs` uses Android’s
  elapsed time to count device sleep and flushes records when the app pauses.
- `lib/` contains the Flutter window, dial, settings editor and keyboard bindings.

MIT license. See [LICENSE](LICENSE).
