//! Native Botline desktop. All network I/O is explicit and off the Rune UI thread.
#![forbid(unsafe_code)]

#[cfg(test)]
mod daemon_test;
mod session;
mod transport;
mod view;

use rune::{AppSpec, TextEdit};
use session::Session;

struct State {
    session: Session,
    route: TextEdit,
    remote: bool,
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
        let remote = cfg!(windows);
        let route = std::env::var("BOTLINE_ROUTE").unwrap_or_default();
        let value = route.strip_prefix("tls:");
        Self {
            session: Session::default(),
            route: TextEdit::new(value.unwrap_or(&route)),
            remote: remote || value.is_some(),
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
    fn connect(&mut self) {
        let route = self.route.text.trim();
        if route.is_empty() {
            self.session.error = "Enter a connection path first.".into();
            return;
        }
        let prefix = if self.remote { "tls:" } else { "" };
        self.session.connect(format!("{prefix}{route}"));
        self.workspace = true;
        self.workers.clear();
        self.drafts.clear();
        self.clear_input();
    }

    fn leave(&mut self) {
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
