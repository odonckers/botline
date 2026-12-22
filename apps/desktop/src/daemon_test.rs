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
