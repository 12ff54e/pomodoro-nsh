use crate::{Session, Settings};
use serde::{Deserialize, Serialize};
use std::{
    collections::BTreeMap,
    fs, io,
    path::{Path, PathBuf},
};

type Parts = BTreeMap<String, u64>;
type Days = BTreeMap<String, BTreeMap<String, Parts>>;

#[derive(Default, Serialize, Deserialize)]
#[serde(default)]
struct Meta {
    sessions: BTreeMap<String, String>,
    parts: BTreeMap<String, BTreeMap<String, String>>,
}

#[derive(Default, Serialize, Deserialize)]
pub struct Record {
    #[serde(default)]
    meta: Meta,
    records: Days,
    #[serde(skip)]
    dirty: bool,
}

impl Record {
    pub fn total(&self, day: &str, id: &str) -> u64 {
        self.records
            .get(day)
            .and_then(|r| r.get(id))
            .map(|p| p.values().copied().fold(0, u64::saturating_add))
            .unwrap_or(0)
    }

    pub fn add(&mut self, day: &str, session: &Session, index: usize, seconds: u64) {
        let part = &session.parts[index];
        if !part.track_time || seconds == 0 {
            return;
        }
        let id = &session.id;
        self.meta
            .sessions
            .entry(id.clone())
            .or_insert_with(|| session.name.clone());
        self.meta
            .parts
            .entry(id.clone())
            .or_default()
            .entry(index.to_string())
            .or_insert_with(|| part.name.clone());
        let count = self
            .records
            .entry(day.to_owned())
            .or_default()
            .entry(id.clone())
            .or_default()
            .entry(index.to_string())
            .or_default();
        *count = count.saturating_add(seconds);
        self.dirty = true;
    }
}

pub struct Store {
    settings: PathBuf,
    history: PathBuf,
}

fn read(path: &Path) -> Result<Option<String>, String> {
    match fs::read_to_string(path) {
        Ok(s) => Ok(Some(s)),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(format!("Cannot read {}: {e}", path.display())),
    }
}

fn save(path: &Path, value: &impl Serialize) -> Result<(), String> {
    let data = serde_json::to_vec_pretty(value).map_err(|e| e.to_string())?;
    let tmp = path.with_extension(format!("{}.tmp", std::process::id()));
    fs::write(&tmp, data)
        .and_then(|_| fs::rename(&tmp, path))
        .map_err(|e| format!("Cannot save {}: {e}", path.display()))
}

impl Store {
    pub fn new(folder: &Path) -> Self {
        Self {
            settings: folder.join("pomodoro.json"),
            history: folder.join("pomodoro_record.json"),
        }
    }

    pub fn load(&self) -> Result<(Settings, Record), String> {
        let original = read(&self.settings)?;
        let settings = match &original {
            Some(text) => Settings::parse(text, &Settings::default())
                .map_err(|e| format!("{}: {e}", self.settings.display()))?,
            None => Settings::default(),
        };
        let record = match read(&self.history)? {
            None => Record::default(),
            Some(text) => serde_json::from_str::<Record>(&text)
                .or_else(|_| {
                    serde_json::from_str::<Days>(&text).map(|records| Record {
                        records,
                        ..Record::default()
                    })
                })
                .map_err(|e| format!("{}: {e}", self.history.display()))?,
        };
        // Save generated IDs before logging any time against them.
        if original
            .as_deref()
            .and_then(|s| serde_json::from_str::<serde_json::Value>(s).ok())
            != Some(serde_json::to_value(&settings).unwrap())
        {
            self.save_settings(&settings)?;
        }
        Ok((settings, record))
    }

    pub fn save_settings(&self, settings: &Settings) -> Result<(), String> {
        save(&self.settings, settings)
    }

    pub fn flush(&self, record: &mut Record) -> Result<(), String> {
        if record.dirty {
            save(&self.history, record)?;
            record.dirty = false;
        }
        Ok(())
    }
}
