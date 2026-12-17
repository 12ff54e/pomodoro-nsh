use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::HashSet;
use uuid::Uuid;

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct Part {
    #[serde(default)]
    pub name: String,
    pub minutes: u32,
    #[serde(default)]
    pub extendable: bool,
    #[serde(default, alias = "trackTime")]
    pub track_time: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct Session {
    #[serde(default)]
    pub id: String,
    pub name: String,
    pub parts: Vec<Part>,
}

impl Session {
    fn pair(name: &str, first: &str, minutes: u32, rest: u32) -> Self {
        Self {
            id: Uuid::new_v4().to_string(),
            name: name.into(),
            parts: vec![
                Part {
                    name: first.into(),
                    minutes,
                    extendable: false,
                    track_time: true,
                },
                Part {
                    name: "Break".into(),
                    minutes: rest,
                    extendable: false,
                    track_time: false,
                },
            ],
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Shortcuts {
    // Defaults for a fresh install must not fill in omitted shortcut entries.
    #[serde(default, alias = "start")]
    pub toggle: String,
    #[serde(default)]
    pub pause: String,
    #[serde(default, alias = "next_part", alias = "continue")]
    pub next_part: String,
}

impl Default for Shortcuts {
    fn default() -> Self {
        Self {
            toggle: "CmdOrCtrl+Shift+S".into(),
            pause: String::new(),
            next_part: "CmdOrCtrl+Shift+C".into(),
        }
    }
}

#[derive(Clone, Debug, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Settings {
    pub sessions: Vec<Session>,
    pub active_session_id: String,
    pub shortcuts: Shortcuts,
}

impl Default for Settings {
    fn default() -> Self {
        let session = Session::pair("Pomodoro", "Work", 25, 5);
        Self {
            active_session_id: session.id.clone(),
            sessions: vec![session],
            shortcuts: Shortcuts::default(),
        }
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Legacy {
    work_minutes: Option<u32>,
    break_minutes: Option<u32>,
    play_minutes: Option<u32>,
    play_break_minutes: Option<u32>,
    session_type: Option<String>,
}

impl Settings {
    pub fn parse(raw: &str, previous: &Settings) -> Result<Self, String> {
        let root: Value = serde_json::from_str(raw).map_err(|e| format!("Invalid JSON: {e}"))?;
        let mut sessions: Vec<Session> = if root.is_array() || root.get("sessions").is_some() {
            serde_json::from_value(root.get("sessions").unwrap_or(&root).clone())
                .map_err(|e| format!("Invalid session list: {e}"))?
        } else if root.get("workMinutes").is_some() || root.get("playMinutes").is_some() {
            let old: Legacy = serde_json::from_value(root.clone()).map_err(|e| e.to_string())?;
            let mut sessions = vec![
                Session::pair(
                    "Pomodoro",
                    "Work",
                    old.work_minutes.unwrap_or(25),
                    old.break_minutes.unwrap_or(5),
                ),
                Session::pair(
                    "Play / Break",
                    "Play",
                    old.play_minutes.unwrap_or(25),
                    old.play_break_minutes.unwrap_or(5),
                ),
            ];
            if old.session_type.as_deref() == Some("play") {
                sessions.swap(0, 1);
            }
            sessions
        } else {
            return Err("Expected a list of sessions or a settings object.".into());
        };

        if !(1..=5).contains(&sessions.len()) {
            return Err("Use 1 to 5 sessions.".into());
        }
        let mut ids = HashSet::new();
        for (i, session) in sessions.iter_mut().enumerate() {
            if session.id.trim().is_empty() {
                session.id = Uuid::new_v4().to_string();
            }
            if !ids.insert(session.id.clone()) {
                return Err("Each session needs a different ID.".into());
            }
            session.name = session.name.trim().into();
            if session.name.is_empty() {
                return Err(format!("Give session {} a name.", i + 1));
            }
            if !(1..=10).contains(&session.parts.len()) {
                return Err(format!("Use 1 to 10 parts in {}.", session.name));
            }
            for (j, part) in session.parts.iter_mut().enumerate() {
                part.name = part.name.trim().into();
                if !(1..=120).contains(&part.minutes) {
                    return Err(format!(
                        "{} · Part {} needs 1 to 120 minutes.",
                        session.name,
                        j + 1
                    ));
                }
            }
        }

        let active = root
            .get("activeSessionId")
            .or_else(|| root.get("activeSession"));
        let requested = active
            .and_then(Value::as_str)
            .unwrap_or(&previous.active_session_id);
        let selected = active
            .and_then(Value::as_u64)
            .and_then(|i| sessions.get(i as usize))
            .or_else(|| sessions.iter().find(|s| s.id == requested))
            .unwrap_or(&sessions[0]);
        let shortcuts = match root.get("shortcuts") {
            None => previous.shortcuts.clone(),
            Some(value) => serde_json::from_value(value.clone())
                .map_err(|e| format!("Invalid shortcuts: {e}"))?,
        };
        Ok(Self {
            active_session_id: selected.id.clone(),
            sessions,
            shortcuts,
        })
    }

    pub fn active(&self) -> &Session {
        self.sessions
            .iter()
            .find(|s| s.id == self.active_session_id)
            .expect("validated active session")
    }
}
