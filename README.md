# Pomodoro

A Windows x64 timer built with [NativeShell](https://github.com/nativeshell/nativeshell), Rust and Flutter. This is a separate implementation of [Pomodoro 0.9.0](https://github.com/12ff54e/pomodoro/tree/10b23d6). It keeps the original JSON files and icon.

![Timer during a sample session](docs/timer.png)

![The same session in dock mode](docs/dock.png)

## Run

Extract the whole ZIP to a writable folder and open `pomodoro.exe`. Keep
`flutter_windows.dll` and `data` beside the executable. The package includes
the Flutter engine. Users don't need the development tools.

Start gives you 25 minutes of work and a 5-minute break. The timer stops
after the last part. Pause freezes the countdown, including overtime.
Next skips the current part and keeps a paused session paused. Stop resets
the timer to the first part.

- Use the arrow in the top right to dock a 360 × 72 always-on-top bar.
  Expand restores the full 420 × 520 window.
- Open Settings to create up to five sessions, each with one to ten parts
  of 1–120 minutes. Use the arrows beside the session name to switch
  sessions while stopped.
- Turn on **Overtime** to keep counting past zero. Use Next to advance
  or Stop to finish. **Track** includes partial parts and overtime in the
  current session’s daily total. Paused seconds never count.
- Session edits take effect on the next run. The clipboard buttons import
  and export settings. Review imported settings and choose Save to apply.
- In the full window, press Space or Enter during a run to advance. When
  stopped, press the left and right arrows or H and L to switch sessions.
- By default Ctrl+Shift+S starts or stops and Ctrl+Shift+C advances.
  You can assign Pause / Resume under Shortcuts. Clear a binding to disable
  it. Settings temporarily releases global shortcuts. A combination already
  in use by another app may be unavailable.

## Keep your data

To bring your history over, close both apps and copy `pomodoro.json`
and `pomodoro_record.json` together from the old app folder to the new
one before first launch. Use copies so you retain the originals. The
timer uses session IDs to match records and saves both files beside
the executable. The first file stores sessions, active ID and shortcuts.
The second groups tracked seconds by date, session ID and part index.

New totals use the local calendar day. Existing date keys are preserved.
The timer writes tracked time at each elapsed minute, on transitions and
on pause, skip, stop or normal exit. The release ZIP excludes user data.

## Build on Windows

Use Flutter 3.29.3 (Dart 3.7.2), stable Rust for x86_64-pc-windows-gnu
and MSYS2 MinGW-w64 GCC. Enable Windows Developer Mode for NativeShell's
symbolic links. Put Flutter and MinGW on PATH. The script also detects
a local SDK in `.tools\flutter` and MinGW in `C:\msys64\mingw64\bin`.
Both package managers pin NativeShell to the same Git revision.

Run these commands in PowerShell from this folder.

```powershell
.\build.ps1
.\dist\Pomodoro\pomodoro.exe
```

The script creates `dist\Pomodoro-windows-x64.zip`. For development, with
the tools on PATH, run `flutter pub get --enforce-lockfile` followed by
`cargo run --locked`. Cargo builds the Flutter UI and starts the Rust host.

## Tests

```powershell
cargo test --locked --no-default-features
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
cargo clippy --release --locked --all-targets -- -D warnings
.\build.ps1 -Smoke
```

The Rust suite runs without Flutter. The widget tests cover both layouts,
settings, clipboard operations and shortcut capture. The smoke test builds
`test/smoke.dart` in a separate target directory and runs a hidden native
window in a fresh folder. It exercises actual platform messages, ticks,
recording, shortcut registration and window geometry. Its test process treats
minutes as seconds and disables sounds.

## Code

- `src/lib.rs` measures elapsed time with a monotonic clock. A running
  session owns a copy of its parts so live edits cannot alter its schedule.
- `src/settings.rs` validates and migrates configuration. `src/storage.rs`
  loads records and replaces JSON files through temporary files.
- `src/main.rs` hosts NativeShell and schedules one callback at a time.
  The `pomodoro/timer` method channel carries commands and snapshots.
- `lib/` contains the Flutter window, dial, settings editor and keyboard bindings.

MIT license. See [LICENSE](LICENSE).
