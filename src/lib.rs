#[cfg(any(target_os = "android", test))]
mod android;
mod settings;
mod storage;

use chrono::{DateTime, Local, TimeDelta, Timelike};
use serde::Serialize;
pub use settings::{Part, Session, Settings};
use std::{
    path::Path,
    time::{Duration, Instant},
};
use storage::{Record, Store};

#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
pub enum Cue {
    Start,
    Pause,
    Transition,
    Finish,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Action {
    Start,
    Stop,
    Pause,
    Resume,
    Next,
}

#[derive(Serialize, Debug)]
#[serde(rename_all = "camelCase")]
pub struct Snapshot<'a> {
    pub settings: &'a Settings,
    pub session: &'a Session,
    pub part: usize,
    pub remaining: i64,
    pub length: i64,
    pub running: bool,
    pub paused: bool,
    pub today: u64,
}

pub struct Timer {
    store: Store,
    settings: Settings,
    record: Record,
    // A running session keeps its original parts when the user edits settings.
    in_progress: Option<Session>,
    part: usize,
    elapsed: Duration,
    last_update: Option<Instant>,
    paused: bool,
    seconds_per_minute: u32,
}

impl Timer {
    pub fn open(folder: &Path, test_mode: bool) -> Result<Self, String> {
        let store = Store::new(folder);
        let (settings, record) = store.load()?;
        Ok(Self {
            store,
            settings,
            record,
            in_progress: None,
            part: 0,
            elapsed: Duration::ZERO,
            last_update: None,
            paused: false,
            seconds_per_minute: if test_mode { 1 } else { 60 },
        })
    }

    fn session(&self) -> &Session {
        self.in_progress
            .as_ref()
            .unwrap_or_else(|| self.settings.active())
    }

    fn length(&self) -> u64 {
        (self.session().parts[self.part].minutes * self.seconds_per_minute) as u64
    }

    pub fn snapshot(&self) -> Snapshot<'_> {
        let day = Local::now().date_naive().to_string();
        Snapshot {
            settings: &self.settings,
            session: self.session(),
            part: self.part,
            remaining: self.length() as i64 - self.elapsed.as_secs() as i64,
            length: self.length() as i64,
            running: self.last_update.is_some(),
            paused: self.paused,
            today: self.record.total(&day, &self.session().id),
        }
    }

    pub fn next_update(&self) -> Duration {
        if self.last_update.is_some() && !self.paused {
            Duration::from_secs(1) - Duration::from_nanos(self.elapsed.subsec_nanos() as u64)
        } else {
            // Refresh the daily total at local midnight, even while idle.
            Duration::from_secs((86400 - Local::now().num_seconds_from_midnight()) as u64)
        }
    }

    fn require_idle(&self) -> Result<(), String> {
        if self.last_update.is_some() {
            return Err("Stop the timer before changing sessions.".into());
        }
        Ok(())
    }

    pub fn preview(&self, json: &str) -> Result<Settings, String> {
        Settings::parse(json, &self.settings)
    }

    fn replace(&mut self, updated: Settings) -> Result<(), String> {
        self.store.save_settings(&updated)?;
        self.settings = updated;
        Ok(())
    }

    pub fn configure(&mut self, json: &str) -> Result<(), String> {
        self.replace(self.preview(json)?)
    }

    pub fn select(&mut self, id: &str) -> Result<(), String> {
        self.require_idle()?;
        let mut updated = self.settings.clone();
        if !updated.sessions.iter().any(|s| s.id == id) {
            return Err("Unknown session.".into());
        }
        updated.active_session_id = id.into();
        self.replace(updated)
    }

    fn reset(&mut self) {
        self.part = 0;
        self.elapsed = Duration::ZERO;
        self.in_progress = None;
        self.last_update = None;
        self.paused = false;
    }

    fn advance(&mut self) {
        if self.part + 1 == self.session().parts.len() {
            self.reset();
        } else {
            self.part += 1;
            self.elapsed = Duration::ZERO;
        }
    }

    pub fn command(
        &mut self,
        method: &str,
        argument: Option<&str>,
        now: Instant,
    ) -> Result<Option<Cue>, String> {
        let text = || argument.ok_or("Expected text.");
        match method {
            "state" => self.update(now),
            "start" => self.action(Action::Start, now),
            "stop" => self.action(Action::Stop, now),
            "pause" => self.action(Action::Pause, now),
            "resume" => self.action(Action::Resume, now),
            "next" => self.action(Action::Next, now),
            "select" => {
                self.select(text()?)?;
                Ok(None)
            }
            "save" => {
                self.configure(text()?)?;
                self.update(now)
            }
            _ => Err("Unknown timer command.".into()),
        }
    }

    pub fn action(&mut self, action: Action, now: Instant) -> Result<Option<Cue>, String> {
        let transition = self.update(now)?;
        let cue = match (self.last_update.is_some(), action) {
            (false, Action::Start) => {
                self.in_progress = Some(self.settings.active().clone());
                self.last_update = Some(now);
                Some(Cue::Start)
            }
            (true, Action::Stop) => {
                self.reset();
                None
            }
            (true, Action::Next) => {
                self.advance();
                None
            }
            (true, Action::Pause) if !self.paused => {
                self.paused = true;
                Some(Cue::Pause)
            }
            (true, Action::Resume) if self.paused => {
                self.paused = false;
                Some(Cue::Pause)
            }
            _ => transition,
        };
        self.flush()?;
        Ok(cue)
    }

    pub fn flush(&mut self) -> Result<(), String> {
        self.store.flush(&mut self.record)
    }

    pub fn update(&mut self, now: Instant) -> Result<Option<Cue>, String> {
        let Some(previous) = self.last_update else {
            return Ok(None);
        };
        self.last_update = Some(now);
        if self.paused {
            return Ok(None);
        }
        self.elapse(now.saturating_duration_since(previous), Local::now())
    }

    // Consume actual elapsed time. A delayed callback may span several parts.
    fn elapse(&mut self, mut delta: Duration, end: DateTime<Local>) -> Result<Option<Cue>, String> {
        let mut cue = None;
        let mut checkpoint = false;
        while !delta.is_zero() && self.last_update.is_some() {
            let length = Duration::from_secs(self.length());
            let extend = self.session().parts[self.part].extendable;
            let step = if extend {
                delta
            } else {
                delta.min(length - self.elapsed)
            };
            let before = self.elapsed.as_secs();
            self.elapsed += step;
            delta -= step;
            let after = self.elapsed.as_secs();
            if after > before {
                let tail = delta + Duration::from_nanos(self.elapsed.subsec_nanos() as u64);
                let until = end - TimeDelta::from_std(tail).unwrap();
                self.track(after - before, until);
                checkpoint |= before / 60 != after / 60;
            }
            if before < length.as_secs() && after >= length.as_secs() {
                if !extend {
                    self.advance();
                }
                cue = Some(if self.last_update.is_none() {
                    Cue::Finish
                } else {
                    Cue::Transition
                });
            }
        }
        if checkpoint || cue.is_some() {
            self.flush()?;
        }
        Ok(cue)
    }

    fn track(&mut self, mut seconds: u64, mut until: DateTime<Local>) {
        let session = self.in_progress.as_ref().expect("running session");
        if !session.parts[self.part].track_time {
            return;
        }
        // Each completed second belongs to the day on which it began.
        while seconds > 0 {
            let start = until - TimeDelta::seconds(1);
            let chunk = seconds.min(start.num_seconds_from_midnight() as u64 + 1);
            self.record
                .add(&start.date_naive().to_string(), session, self.part, chunk);
            until -= TimeDelta::seconds(chunk as i64);
            seconds -= chunk;
        }
    }
}

#[cfg(test)]
mod tests;
