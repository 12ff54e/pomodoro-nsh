use crate::Timer;
#[cfg(target_os = "android")]
use jni::{
    objects::{JClass, JString},
    sys::{jlong, jstring},
    JNIEnv,
};
use serde_json::{json, Value};
use std::{
    path::Path,
    sync::Mutex,
    time::{Duration, Instant},
};

// Keep the session across Activity recreation. Android's elapsedRealtime
// includes deep sleep, which Instant on its own does not count.
struct SessionClock {
    timer: Timer,
    origin: Instant,
    started_ms: u64,
}

static SESSION: Mutex<Option<SessionClock>> = Mutex::new(None);

pub(crate) fn dispatch(
    folder: &str,
    method: &str,
    argument: &str,
    elapsed_ms: u64,
) -> Result<Value, String> {
    let mut slot = SESSION.lock().map_err(|_| "Timer unavailable.")?;
    if slot.is_none() {
        *slot = Some(SessionClock {
            timer: Timer::open(Path::new(folder), false)?,
            origin: Instant::now(),
            started_ms: elapsed_ms,
        });
    }
    let session = slot.as_mut().ok_or("Timer unavailable.")?;
    let timer = &mut session.timer;
    if method == "preview" {
        return Ok(json!({"data": timer.preview(argument)?}));
    }
    let now = session.origin + Duration::from_millis(elapsed_ms.saturating_sub(session.started_ms));
    let cue = if method == "suspend" {
        let cue = timer.update(now)?;
        timer.flush()?;
        cue
    } else {
        timer.command(method, Some(argument), now)?
    };
    Ok(json!({
        "data": timer.snapshot(),
        "cue": cue,
        "delayMs": timer.next_update().as_millis(),
    }))
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "system" fn Java_com_pomodoro_nsh_MainActivity_dispatch(
    mut env: JNIEnv,
    _class: JClass,
    folder: JString,
    method: JString,
    argument: JString,
    elapsed_ms: jlong,
) -> jstring {
    let mut read = |s: &JString| {
        env.get_string(s)
            .map(String::from)
            .map_err(|e| e.to_string())
    };
    let result = (|| {
        dispatch(
            &read(&folder)?,
            &read(&method)?,
            &read(&argument)?,
            elapsed_ms as u64,
        )
    })();
    let response = result.unwrap_or_else(|error| json!({"error": error}));
    env.new_string(response.to_string())
        .map(JString::into_raw)
        .unwrap_or(std::ptr::null_mut())
}
