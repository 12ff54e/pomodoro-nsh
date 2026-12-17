use super::*;
use chrono::TimeZone;
use std::{fs, path::PathBuf};
use uuid::Uuid;

struct Temp(PathBuf);
impl Temp {
    fn new() -> Self {
        let path = std::env::temp_dir().join(format!("pomodoro-test-{}", Uuid::new_v4()));
        fs::create_dir(&path).unwrap();
        Self(path)
    }
    fn timer(&self) -> Timer {
        Timer::open(&self.0, true).unwrap()
    }
    fn stored(&self) -> u64 {
        let timer = self.timer();
        let value = serde_json::to_value(timer.record).unwrap();
        value["records"]
            .as_object()
            .unwrap()
            .values()
            .flat_map(|day| day.as_object().unwrap().values())
            .flat_map(|parts| parts.as_object().unwrap().values())
            .map(|v| v.as_u64().unwrap())
            .sum()
    }
}
impl Drop for Temp {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn secs(n: u64) -> Duration {
    Duration::from_secs(n)
}

#[test]
fn android_suspends_and_catches_up_across_parts() {
    let dir = Temp::new();
    let send = |method, now| android::dispatch(dir.0.to_str().unwrap(), method, "", now).unwrap();
    let start = send("start", 100);
    assert_eq!(start["cue"], "Start");
    assert_eq!(start["delayMs"], 1000);
    let suspended = send("suspend", 4650);
    assert_eq!(suspended["delayMs"], 450);
    assert_eq!(dir.stored(), 4);

    // Android may deliver no callbacks until after the work period ends.
    let resumed = send("state", 1_510_100);
    assert_eq!(resumed["cue"], "Transition");
    assert_eq!(resumed["data"]["part"], 1);
    assert_eq!(resumed["data"]["remaining"], 290);
    assert_eq!(dir.stored(), 1500);
    send("pause", 1_510_100);
    send("suspend", 1_510_200);
    let paused = send("state", 1_800_100);
    assert_eq!(paused["data"]["remaining"], 290);
    assert_eq!(paused["data"]["paused"], true);
    send("stop", 1_800_100);
}

#[test]
fn defaults_and_stable_id() {
    let dir = Temp::new();
    let t = Timer::open(&dir.0, false).unwrap();
    assert_eq!(t.snapshot().remaining, 1500);
    assert_eq!(t.settings.active().parts[1].minutes, 5);
    assert_eq!(t.settings, dir.timer().settings);
}

#[test]
fn delay_crosses_both_parts_and_records_only_work() {
    let dir = Temp::new();
    let mut t = dir.timer();
    let now = Instant::now();
    assert_eq!(t.action(Action::Start, now).unwrap(), Some(Cue::Start));
    assert_eq!(t.update(now + secs(40)).unwrap(), Some(Cue::Finish));
    assert!(!t.snapshot().running);
    assert_eq!(t.snapshot().remaining, 25);
    assert_eq!(dir.stored(), 25);
}

#[test]
fn transition_carries_spare_time() {
    let dir = Temp::new();
    let mut t = dir.timer();
    let now = Instant::now();
    t.action(Action::Start, now).unwrap();
    assert_eq!(t.update(now + secs(26)).unwrap(), Some(Cue::Transition));
    assert_eq!(t.snapshot().part, 1);
    assert_eq!(t.snapshot().remaining, 4);
    assert_eq!(dir.stored(), 25);
}

#[test]
fn pause_preserves_fraction_and_next_preserves_pause() {
    let dir = Temp::new();
    let mut t = dir.timer();
    let now = Instant::now();
    t.action(Action::Start, now).unwrap();
    t.action(Action::Pause, now + Duration::from_millis(3500))
        .unwrap();
    t.action(Action::Resume, now + secs(90)).unwrap();
    t.action(Action::Pause, now + Duration::from_millis(90520))
        .unwrap();
    assert_eq!(t.snapshot().remaining, 21);
    assert_eq!(t.action(Action::Next, now + secs(99)).unwrap(), None);
    t.update(now + secs(120)).unwrap();
    assert!(t.snapshot().paused);
    assert_eq!(t.snapshot().remaining, 5);
    assert_eq!(dir.stored(), 4);
    t.action(Action::Next, now + secs(121)).unwrap();
    assert!(!t.snapshot().running);
    assert!(!t.snapshot().paused);
}

#[test]
fn overtime_only_counts_unpaused_seconds_once() {
    let dir = Temp::new();
    let mut t = dir.timer();
    t.settings.sessions[0].parts[0].extendable = true;
    let now = Instant::now();
    t.action(Action::Start, now).unwrap();
    assert_eq!(t.update(now + secs(25)).unwrap(), Some(Cue::Transition));
    assert_eq!(dir.stored(), 25);
    assert_eq!(t.update(now + secs(26)).unwrap(), None);
    t.action(Action::Pause, now + secs(29)).unwrap();
    t.update(now + secs(55)).unwrap();
    assert_eq!(t.snapshot().remaining, -4);
    t.action(Action::Resume, now + secs(60)).unwrap();
    t.action(Action::Stop, now + secs(63)).unwrap();
    assert_eq!(dir.stored(), 32);
    t.action(Action::Start, now + secs(64)).unwrap();
    t.action(Action::Stop, now + secs(65)).unwrap();
    assert_eq!(dir.stored(), 33);
}

#[test]
fn midnight_splits_work_by_local_date() {
    let dir = Temp::new();
    let mut t = dir.timer();
    let end = Local.with_ymd_and_hms(2026, 2, 2, 0, 0, 2).unwrap();
    t.action(Action::Start, Instant::now()).unwrap();
    t.elapse(secs(8), end).unwrap();
    let id = &t.settings.active_session_id;
    assert_eq!(t.record.total("2026-02-01", id), 6);
    assert_eq!(t.record.total("2026-02-02", id), 2);
}

#[test]
fn old_ids_and_shortcuts_round_trip() {
    let dir = Temp::new();
    let mut t = dir.timer();
    t.configure(r#"{"sessions":[{"name":"A","parts":[{"minutes":1}]},{"name":"B","parts":[{"minutes":120}]}],"activeSession":1,"shortcuts":{"start":"Ctrl+Q","continue":"Ctrl+F"}}"#).unwrap();
    assert_eq!(t.settings.active().name, "B");
    assert_eq!(t.settings.shortcuts.next_part, "Ctrl+F");
    assert_eq!(t.settings.shortcuts.toggle, "Ctrl+Q");
    assert_eq!(dir.timer().settings, t.settings);
    let old = t
        .preview(r#"{"workMinutes":12,"playMinutes":17,"breakMinutes":4}"#)
        .unwrap();
    assert_eq!(old.sessions[0].parts[1].minutes, 4);
    assert_eq!(old.sessions[1].parts[0].minutes, 17);
}

#[test]
fn explicit_shortcuts_do_not_inherit_defaults() {
    let dir = Temp::new();
    let mut timer = dir.timer();
    timer
        .configure(r#"{"workMinutes":25,"shortcuts":{"pause":"Alt+KeyP"}}"#)
        .unwrap();
    let keys = dir.timer().settings.shortcuts;
    assert_eq!(keys.pause, "Alt+KeyP");
    assert!(keys.toggle.is_empty());
    assert!(keys.next_part.is_empty());

    timer
        .configure(r#"{"workMinutes":25,"shortcuts":{}}"#)
        .unwrap();
    let cleared = dir.timer().settings.shortcuts;
    assert!(cleared.toggle.is_empty() && cleared.pause.is_empty() && cleared.next_part.is_empty());
}

#[test]
fn invalid_input_never_replaces_the_saved_file() {
    let dir = Temp::new();
    let mut t = dir.timer();
    for json in [
        "{}",
        "[]",
        "null",
        "{",
        r#"[{"name":"","parts":[{"minutes":15}]}]"#,
        r#"[{"name":"A","parts":[]}]"#,
        r#"[{"name":"A","parts":[{"minutes":121}]}]"#,
        r#"[{"name":"A","parts":[{"minutes":0}]}]"#,
        r#"[{"name":"A","id":"1","parts":[{"minutes":25}]},{"name":"B","id":"1","parts":[{"minutes":1}]}]"#,
    ] {
        assert!(t.configure(json).is_err());
    }
    assert_eq!(dir.timer().settings, t.settings);
}

#[test]
fn switches_scoped_totals_and_blocks_live_switches() {
    let dir = Temp::new();
    let mut t = dir.timer();
    t.configure(r#"{"workMinutes":1}"#).unwrap();
    let other = t.settings.sessions[1].id.clone();
    let now = Instant::now();
    t.action(Action::Start, now).unwrap();
    assert!(t.select(&other).is_err());
    let mut next = t.settings.clone();
    next.sessions[0].parts[0].minutes = 2;
    t.configure(&serde_json::to_string(&next).unwrap()).unwrap();
    assert_eq!(t.snapshot().remaining, 1);
    t.action(Action::Stop, now + secs(12)).unwrap();
    assert_eq!(dir.stored(), 1);
    assert_eq!(t.snapshot().remaining, 2);
    t.select(&other).unwrap();
    assert_eq!(dir.timer().settings.active_session_id, other);
    assert_eq!(t.snapshot().today, 0);
}

#[test]
fn read_old_history_and_protect_corrupt_files() {
    let dir = Temp::new();
    let path = dir.0.join("pomodoro_record.json");
    fs::write(&path, r#"{"2026-01-01":{"old":{"0":45}}}"#).unwrap();
    assert_eq!(dir.stored(), 45);
    fs::write(&path, "bad data").unwrap();
    assert!(Timer::open(&dir.0, false).is_err());
    assert_eq!(fs::read_to_string(&path).unwrap(), "bad data");
}
