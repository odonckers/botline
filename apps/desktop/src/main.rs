//! Native Botline desktop. All network I/O is explicit and off the Rune UI thread.
#![forbid(unsafe_code)]

#[cfg(test)]
mod daemon_test;
mod session;
mod transport;
mod view;

use rune::{AppSpec, TextEdit};
use session::Session;

use transport::pair::{Invite, Paired};

#[derive(Clone, Copy, PartialEq, Eq)]
enum Mode {
    Local,
    Saved,
    File,
    Pair,
}

enum Pairing {
    Idle,
    Review(Invite),
    Pending(std::sync::mpsc::Receiver<Result<Paired, &'static str>>),
}

struct State {
    session: Session,
    route: TextEdit,
    mode: Mode,
    pairing: Pairing,
    notice: String,
    workspace: bool,
    draft: TextEdit,
    tasks_open: bool,
    sidebar: bool,
    workers: std::collections::HashMap<String, (String, String)>,
    drafts: std::collections::HashMap<(String, String), TextEdit>,
    confirmation: Option<(String, session::Approval, bool)>,
    sample: bool,
}

impl Default for State {
    fn default() -> Self {
        let route = std::env::var("BOTLINE_ROUTE")
            .ok()
            .filter(|value| value.starts_with("tls:") || std::path::Path::new(value).is_absolute())
            .unwrap_or_default();
        let value = route.strip_prefix("tls:");
        Self {
            session: Session::default(),
            route: TextEdit::new(value.unwrap_or(&route)),
            mode: if value.is_some() {
                Mode::File
            } else if cfg!(windows) {
                Mode::Saved
            } else {
                Mode::Local
            },
            pairing: Pairing::Idle,
            notice: String::new(),
            workspace: false,
            draft: TextEdit::new(""),
            tasks_open: true,
            sidebar: false,
            workers: Default::default(),
            drafts: Default::default(),
            confirmation: None,
            sample: false,
        }
    }
}

impl State {
    fn select(&mut self, mode: Mode) {
        if !matches!(self.pairing, Pairing::Pending(_)) {
            self.mode = mode;
            self.route = if mode == Mode::Pair {
                TextEdit::new("").secure()
            } else {
                TextEdit::new("")
            };
            self.session.error.clear();
            self.notice.clear();
            self.pairing = Pairing::Idle;
        }
    }

    fn pair(&mut self) {
        if matches!(self.pairing, Pairing::Review(_))
            && let Pairing::Review(invite) = std::mem::replace(&mut self.pairing, Pairing::Idle)
        {
            self.pairing = Pairing::Pending(invite.start(self.session.wake.clone()));
        }
    }

    fn connect(&mut self) {
        if !matches!(self.pairing, Pairing::Idle) {
            return;
        }
        if self.mode == Mode::Pair {
            let parsed = Invite::parse(&self.route.text);
            self.select(Mode::Pair);
            match parsed {
                Ok(invite) => self.pairing = Pairing::Review(invite),
                Err(message) => self.session.error = message.into(),
            }
            return;
        }
        self.notice.clear();
        let route = self.route.text.trim();
        if route.is_empty() {
            self.session.error = if self.mode == Mode::Saved {
                "Enter the saved host and port first."
            } else {
                "Enter a connection path first."
            }
            .into();
            return;
        }
        let prefix = match self.mode {
            Mode::File => "tls:",
            Mode::Saved => "saved:",
            Mode::Local if std::path::Path::new(route).is_absolute() => "",
            _ => {
                self.session.error = "Use an absolute path for a local socket.".into();
                return;
            }
        };
        self.session.connect(format!("{prefix}{route}"));
        self.workspace = true;
        self.workers.clear();
        self.drafts.clear();
        self.clear_input();
    }

    fn leave(&mut self) {
        if self.mode == Mode::Pair {
            self.select(Mode::Pair);
        }
        self.session.disconnect();
        let wake = self.session.wake.clone();
        self.session = Session::default();
        self.session.wake = wake;
        self.workspace = false;
        self.workers.clear();
        self.drafts.clear();
        self.sample = false;
        self.clear_input();
    }

    fn clear_input(&mut self) {
        self.confirmation = None;
        self.draft = TextEdit::new("");
    }

    fn poll(&mut self) -> bool {
        if let Pairing::Pending(rx) = &self.pairing {
            let result = match rx.try_recv() {
                Ok(result) => result,
                Err(std::sync::mpsc::TryRecvError::Empty) => return false,
                Err(_) => Err("Pairing interrupted. Check devices on the host."),
            };
            self.pairing = Pairing::Idle;
            match result {
                Ok(paired) => {
                    self.select(Mode::Saved);
                    self.route = TextEdit::new(paired.address);
                    let location = if paired.persistent {
                        "in your system credential store"
                    } else {
                        "for this process only"
                    };
                    self.notice = format!("Paired as {}. Saved {location}.", paired.role);
                }
                Err(message) => self.session.error = message.to_owned(),
            }
            return true;
        }
        if !self.workspace || self.sample {
            return false;
        }
        let before = (self.session.bot.clone(), self.session.thread.clone());
        let changed = self.session.poll();
        if changed && !self.session.connected {
            self.workers.clear();
            self.drafts.clear();
        }
        if changed
            && (!self.session.connected
                || before.0 != self.session.bot
                || before.1 != self.session.thread)
        {
            self.clear_input();
        }
        if let Some((thread, request, _)) = &self.confirmation
            && (!self.session.can_decide()
                || &self.session.thread != thread
                || !self.session.approvals.contains(request))
        {
            self.confirmation = None;
        }
        changed
    }

    fn confirm(&mut self) {
        self.poll();
        if let Some((_, request, allow)) = self.confirmation.take()
            && !self.sample
            && self.session.can_decide()
        {
            self.session.decide(&request.id, allow);
        }
    }

    fn submit(&mut self) {
        let thread = self.session.thread.clone();
        self.poll();
        let value = self.draft.text.trim();
        if !self.sample
            && !value.is_empty()
            && thread == self.session.thread
            && self.session.can_send()
            && self.session.send(value)
        {
            self.draft = TextEdit::new("");
        }
    }
}

fn spec() -> AppSpec<State> {
    let mut app = AppSpec::new("Botline", (1180.0, 760.0), State::default, view::root);
    app.min_size = Some((920.0, 580.0));
    app.setup = Some(|s, wake| s.session.wake = Some(wake));
    app.on_key = Some(|s, event, _| view::shortcut(s, event));
    app.poll = Some(|s, _, _| s.poll());
    app.scenes = &[("workspace", view::sample)];
    app
}

fn main() {
    rune::run(spec());
}

#[cfg(test)]
mod tests {
    use super::*;
    use rune::{Env, Runtime};

    fn tap(rt: &mut Runtime<State>, key: &str) {
        let (x, y) = rt.find(key).unwrap_or_else(|| panic!("missing {key}"));
        rt.pointer_down(x, y);
        rt.pointer_up(x, y);
        for _ in 0..4 {
            rt.frame(1. / 60.);
        }
    }

    #[test]
    fn invitation_is_masked_and_cleared_on_review_cancel_error_or_switch() {
        let mut rt = Runtime::new(
            State::default(),
            view::root,
            (920., 580.),
            Env::new(false, 1.),
        );
        rt.frame(0.);
        tap(&mut rt, "pair");
        let link = format!(
            "botd-pair://nas:7443?code=0000-0000-0000-0000&fp={}",
            "0".repeat(64)
        );
        for action in ["cancel-pair", "error", "saved"] {
            assert!(rt.state.route.is_secure());
            tap(&mut rt, "invitation");
            let input = if action == "error" {
                "private-invalid".to_owned()
            } else {
                link.clone()
            };
            rt.key(rune::KeyEvent::from(rune::Key::Text(input)));
            rt.frame(0.02);
            assert!(!rt.state.route.text.is_empty());
            if action == "saved" {
                tap(&mut rt, action);
                assert!(!rt.state.route.is_secure());
            } else {
                tap(&mut rt, "connect");
                assert!(rt.state.route.text.is_empty());
                if action == "error" {
                    assert!(
                        !rt.state.session.error.is_empty()
                            && !rt.state.session.error.contains("private-invalid")
                    );
                } else {
                    assert!(
                        matches!(&rt.state.pairing, Pairing::Review(i) if i.address=="nas:7443")
                    );
                    tap(&mut rt, action);
                }
            }
            assert!(matches!(rt.state.pairing, Pairing::Idle));
            assert!(!rt.state.workspace && rt.state.route.text.is_empty());
        }
    }

    #[test]
    fn explore_and_return_to_connection_screen() {
        for size in [(920., 580.), (1180., 760.)] {
            let mut rt = Runtime::new(
                State::default(),
                view::root,
                size,
                Env {
                    system_dark: false,
                    scale: 1.,
                },
            );
            rt.frame(0.);
            tap(&mut rt, "example");
            assert!(rt.state.sample);
            assert!(rt.find("send").is_none());
            tap(&mut rt, "worker-Clover-worker-0");
            assert_eq!(rt.state.session.thread, "Clover-worker-0");
            tap(&mut rt, "bot-Atlas");
            tap(&mut rt, "bot-Clover");
            assert_eq!(rt.state.session.thread, "Clover-worker-0");
            tap(&mut rt, "home");
            assert_eq!(rt.state.session.thread, "Clover-home");
            tap(&mut rt, "tasks");
            assert!(rt.find("worker-Clover-worker-0").is_none());
            tap(&mut rt, "sidebar");
            assert!(rt.find("rail").is_some());
            tap(&mut rt, "bot-Atlas");
            assert_eq!(rt.state.session.bot, "Atlas");
            tap(&mut rt, "tasks");
            assert!(rt.find("worker-Atlas-worker-0").is_some());
            tap(&mut rt, "sidebar");
            assert!(rt.find("rail").is_none());
            tap(&mut rt, "leave");
            assert!(rt.state.session.messages.is_empty());
            assert!(rt.find("route").is_some());
        }
    }

    #[test]
    fn cycle_tabs_wraps_and_leaves_plain_tab_for_focus() {
        let mut state = State::default();
        view::sample(&mut state);
        let mut event = rune::KeyEvent {
            key: rune::Key::Tab,
            mods: rune::Mods::NONE,
        };
        assert!(!view::shortcut(&mut state, &event));
        event.mods.ctrl = true;
        event.mods.shift = true;
        assert!(view::shortcut(&mut state, &event));
        assert_eq!(state.session.bot, "Fern");
        event.mods.shift = false;
        assert!(view::shortcut(&mut state, &event));
        assert_eq!(state.session.bot, "Clover");
    }

    #[test]
    fn native_tab_shortcuts_keep_drafts_scoped_to_their_bot() {
        let mut state = State::default();
        view::sample(&mut state);
        state.draft = TextEdit::new("Clover only");
        let shortcut = |value: char| rune::KeyEvent {
            key: rune::Key::Command(value),
            mods: rune::Mods::CMD,
        };
        assert!(view::shortcut(&mut state, &shortcut('b')));
        assert!(state.sidebar);
        assert!(view::shortcut(&mut state, &shortcut('j')));
        assert!(!state.tasks_open);
        assert!(view::shortcut(&mut state, &shortcut('2')));
        assert_eq!(state.session.bot, "Atlas");
        assert!(state.draft.text.is_empty());
        assert!(view::shortcut(&mut state, &shortcut('1')));
        assert_eq!(state.draft.text, "Clover only");
        state.leave();
        assert!(state.drafts.is_empty());
        assert!(!view::shortcut(&mut state, &shortcut('3')));
    }
}
