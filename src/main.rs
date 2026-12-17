#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use nativeshell::{
    codec::{value::to_value, MethodCall, MethodCallReply, MethodInvoker, Value},
    shell::{exec_bundle, Context, ContextOptions, EngineHandle, Handle, MethodCallHandler},
};
use pomodoro::{Action, Cue, Timer};
use std::{cell::RefCell, rc::Weak, time::Instant};

nativeshell::include_flutter_plugins!();

const CHANNEL: &str = "pomodoro/timer";

fn main() {
    exec_bundle();
    let context = Context::new(ContextOptions {
        app_namespace: "Pomodoro".into(),
        flutter_plugins: flutter_get_plugins(),
        ..Default::default()
    })
    .expect("NativeShell startup");
    let folder = std::env::current_exe()
        .unwrap()
        .parent()
        .unwrap()
        .to_owned();
    let test_mode = std::env::var("POMODORO_TEST_MODE").as_deref() == Ok("1");
    let bridge = Bridge {
        context: context.weak(),
        timer: Timer::open(&folder, test_mode),
        owner: Weak::new(),
        wakeup: None,
        client: None,
        silent: test_mode,
    };
    let _registration = bridge.register(context.weak(), CHANNEL);
    context
        .window_manager
        .borrow_mut()
        .create_window(Value::Null, None)
        .expect("Pomodoro window");
    context.run_loop.borrow().run();
}

struct Bridge {
    context: Context,
    timer: Result<Timer, String>,
    owner: Weak<RefCell<Self>>,
    wakeup: Option<Handle>,
    client: Option<MethodInvoker<Value>>,
    silent: bool,
}

impl MethodCallHandler for Bridge {
    fn assign_weak_self(&mut self, owner: Weak<RefCell<Self>>) {
        self.owner = owner;
    }

    fn on_method_call(
        &mut self,
        call: MethodCall<Value>,
        reply: MethodCallReply<Value>,
        engine: EngineHandle,
    ) {
        self.client = self.context.get().map(|ctx| {
            ctx.message_manager
                .borrow()
                .get_method_invoker(engine, CHANNEL)
        });
        match self.dispatch(&call.method, &call.args) {
            Ok(value) => reply.send_ok(value),
            Err(message) => reply.send_error("timer", Some(&message), Value::Null),
        }
    }

    fn on_engine_destroyed(&mut self, _: EngineHandle) {
        self.wakeup = None;
        self.client = None;
        if let Ok(timer) = &mut self.timer {
            let _ = timer.action(Action::Stop, Instant::now());
        }
    }
}

impl Bridge {
    fn dispatch(&mut self, method: &str, args: &Value) -> Result<Value, String> {
        let timer = self.timer.as_mut().map_err(|e| e.clone())?;
        let text = || match args {
            Value::String(s) => Ok(s.as_str()),
            _ => Err("Expected text.".to_owned()),
        };
        let now = Instant::now();
        let cue = match method {
            "state" => timer.update(now)?,
            "start" => timer.action(Action::Start, now)?,
            "stop" => timer.action(Action::Stop, now)?,
            "pause" => timer.action(Action::Pause, now)?,
            "resume" => timer.action(Action::Resume, now)?,
            "next" => timer.action(Action::Next, now)?,
            "select" => {
                timer.select(text()?)?;
                None
            }
            "save" => {
                timer.configure(text()?)?;
                timer.update(now)?
            }
            "preview" => return to_value(timer.preview(text()?)?).map_err(|e| format!("{e:?}")),
            _ => return Err("Unknown timer command.".into()),
        };
        if let Some(cue) = cue.filter(|_| !self.silent) {
            play(cue);
        }
        let state = to_value(timer.snapshot()).map_err(|e| format!("{e:?}"))?;
        self.schedule();
        Ok(state)
    }

    // Dropping the previous NativeShell handle cancels its callback. Repeated
    // stop/start commands can never leave a second ticking worker behind.
    fn schedule(&mut self) {
        let (Some(ctx), Ok(timer)) = (self.context.get(), &self.timer) else {
            return;
        };
        let owner = self.owner.clone();
        self.wakeup = Some(
            ctx.run_loop
                .borrow()
                .schedule(timer.next_update(), move || {
                    let Some(owner) = owner.upgrade() else { return };
                    let mut bridge = owner.borrow_mut();
                    let (method, value) = match bridge.dispatch("state", &Value::Null) {
                        Ok(value) => ("tick", value),
                        Err(message) => {
                            bridge.schedule();
                            ("error", Value::String(message))
                        }
                    };
                    if let Some(client) = &bridge.client {
                        let _ = client.call_method(method, value, |_| {});
                    }
                }),
        );
    }
}

#[cfg(windows)]
fn play(cue: Cue) {
    #[link(name = "kernel32")]
    extern "system" {
        fn Beep(frequency: u32, duration: u32) -> i32;
    }
    std::thread::spawn(move || {
        let (hz, ms, count) = match cue {
            Cue::Start | Cue::Finish => (660, 600, 1),
            Cue::Pause => (440, 100, 2),
            Cue::Transition => (880, 150, 3),
        };
        for i in 0..count {
            if i != 0 {
                std::thread::sleep(std::time::Duration::from_millis(150));
            }
            // SAFETY: Beep accepts two integer values, both in the documented range.
            unsafe {
                Beep(hz, ms);
            }
        }
    });
}

#[cfg(not(windows))]
fn play(_: Cue) {}
