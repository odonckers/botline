//! Run through tests/daemon.py with an isolated local server.
use super::{State, spec};
use rune::{App, Env, Key, KeyEvent, Runtime};
use std::time::{Duration, Instant};

fn tap(rt: &mut Runtime<State>, key: &str) {
    let (x, y) = rt.find(key).unwrap_or_else(|| panic!("missing {key}"));
    rt.pointer_down(x, y);
    rt.pointer_up(x, y);
    rt.frame(1.0 / 60.0);
}

fn wait(rt: &mut Runtime<State>, stage: &str, ready: impl Fn(&State) -> bool) {
    let deadline = Instant::now() + Duration::from_secs(20);
    loop {
        rt.frame(1.0 / 60.0);
        let session = &rt.state.session;
        assert!(session.error.is_empty(), "{stage}: {}", session.error);
        if ready(&rt.state) {
            return;
        }
        assert!(
            Instant::now() < deadline,
            "{stage} timed out, status {}, {} messages",
            session.status,
            session.messages.len()
        );
        std::thread::sleep(Duration::from_millis(16));
    }
}

fn connect(bot: &str, thread: &str) -> Runtime<State> {
    let mut rt = App::new(spec()).headless_runtime((1180., 760.), Env::new(false, 1.));
    rt.frame(0.);
    tap(&mut rt, "connect");
    wait(&mut rt, "connect", |s| s.session.can_send());
    assert!(!rt.state.sample);
    assert_eq!(rt.state.session.bot, bot);
    assert_eq!(rt.state.session.thread, thread);
    rt
}

fn transcript(rt: &mut Runtime<State>, prompt: &str, reply: &str) -> Vec<String> {
    wait(rt, "committed reply", |s| {
        s.session.can_send()
            && s.session
                .messages
                .iter()
                .any(|m| m.author == "assistant" && !m.streaming && m.text.trim() == reply)
    });
    let messages = &rt.state.session.messages;
    assert_eq!(messages.len(), 2);
    assert_eq!(messages[0].author, "user");
    assert_eq!(messages[0].text, prompt);
    assert_eq!(messages[1].author, "assistant");
    assert_ne!(messages[0].item, messages[1].item);
    assert!(messages.iter().all(|m| !m.item.is_empty() && !m.streaming));
    messages.iter().map(|m| m.item.clone()).collect()
}

#[test]
#[ignore = "needs the disposable botd and scripted provider in tests/daemon.py"]
fn send_and_reattach() {
    let bot = std::env::var("BOTLINE_TEST_BOT").expect("run tests/daemon.py");
    let thread = std::env::var("BOTLINE_TEST_THREAD").expect("run tests/daemon.py");
    let prompt = format!("Check build {bot}");
    let reply = format!("Build {bot} passed");
    let mut rt = connect(&bot, &thread);
    match std::env::var("BOTLINE_TEST_STAGE").as_deref() {
        Ok("send") => {
            assert!(rt.state.session.messages.is_empty());
            tap(&mut rt, "message");
            rt.key(KeyEvent::from(Key::Text(prompt.clone())));
            rt.frame(1.0 / 60.0);
            assert_eq!(rt.state.draft.text, prompt);
            tap(&mut rt, "send");
            assert!(rt.state.draft.text.is_empty());
            let ids = transcript(&mut rt, &prompt, &reply);
            drop(rt);
            let mut restored = connect(&bot, &thread);
            assert_eq!(transcript(&mut restored, &prompt, &reply), ids);
        }
        Ok("restore") => {
            transcript(&mut rt, &prompt, &reply);
        }
        _ => panic!("run tests/daemon.py"),
    }
}

#[test]
#[ignore = "needs the disposable TLS server in tests/pair.py"]
fn pair_and_restore() {
    use crate::{Mode, Pairing};
    let mut rt = App::new(spec()).headless_runtime((920., 580.), Env::new(false, 1.));
    assert!(!rune::credentials::Credentials::system().is_persistent());
    let role = std::env::var("BOTLINE_TEST_ROLE").unwrap();
    let mut thread = String::new();
    let address = std::env::var("BOTLINE_TEST_ADDRESS").unwrap();
    let sync = std::path::PathBuf::from(std::env::var_os("BOTLINE_TEST_SYNC").unwrap());
    let mut invite = String::new();
    std::io::stdin().read_line(&mut invite).unwrap();
    // A failed pin must not consume the invitation or create a saved account.
    let mut wrong = crate::Invite::parse(invite.trim()).unwrap();
    wrong.fingerprint = "0".repeat(64);
    assert!(
        wrong
            .start(None)
            .recv_timeout(Duration::from_secs(15))
            .unwrap()
            .is_err()
    );
    rt.frame(0.);
    tap(&mut rt, "pair");
    tap(&mut rt, "invitation");
    rt.key(KeyEvent::from(Key::Text(invite.trim().to_owned())));
    rt.frame(0.02);
    tap(&mut rt, "connect");
    assert!(matches!(&rt.state.pairing,Pairing::Review(i) if i.address==address));
    assert!(rt.state.route.text.is_empty() && !rt.state.workspace);
    tap(&mut rt, "confirm-pair");
    wait(&mut rt, "pair", |s| s.mode == Mode::Saved);
    assert!(rt.state.notice.contains(&role) && rt.state.notice.contains("process only"));
    assert!(!rt.state.session.connected);
    assert_eq!(rt.state.route.text, address);
    for stage in ["paired", "reopened"] {
        if stage == "paired" {
            tap(&mut rt, "connect");
            wait(&mut rt, "load both tabs", |s| {
                s.session.bots.len() == 2 && !s.session.thread.is_empty()
            });
            let other = rt
                .state
                .session
                .bots
                .iter()
                .find(|b| b.id != rt.state.session.bot)
                .unwrap()
                .clone();
            thread = other.standing;
            tap(&mut rt, &format!("bot-{}", other.id));
        } else {
            tap(&mut rt, "reconnect");
        }
        wait(&mut rt, stage, |s| {
            s.session.live
                && s.session.thread == thread
                && s.session.role == role
                && (role == "observer" || s.session.can_send())
                && !s.session.busy
        });
        assert_eq!(rt.state.session.can_send(), role == "operator");
        if stage == "paired" && role == "operator" {
            tap(&mut rt, "message");
            rt.key(KeyEvent::from(Key::Text("unsent".into())));
            rt.frame(0.03);
            assert_eq!(rt.state.draft.text, "unsent");
        } else {
            assert!(rt.state.draft.text.is_empty());
        }
        std::fs::write(sync.join(stage), b"ready").unwrap();
        let until = Instant::now() + Duration::from_secs(45);
        while rt.state.session.connected || !sync.join(format!("{stage}-done")).exists() {
            assert!(Instant::now() < until, "daemon did not disconnect");
            rt.frame(0.03);
            std::thread::sleep(Duration::from_millis(30));
        }
        assert!(rt.state.session.bots.is_empty() && rt.state.session.messages.is_empty());
        assert!(rt.state.draft.text.is_empty() && rt.state.confirmation.is_none());
    }
    tap(&mut rt, "reconnect");
    let deadline = Instant::now() + Duration::from_secs(12);
    while rt.state.session.connected {
        assert!(Instant::now() < deadline);
        rt.frame(0.03);
        assert!(rt.state.session.role.is_empty());
        std::thread::sleep(Duration::from_millis(30));
    }
    assert!(!rt.state.session.error.is_empty() && rt.state.session.bots.is_empty());
}
