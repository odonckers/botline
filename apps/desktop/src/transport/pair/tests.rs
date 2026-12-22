use super::*;
use std::io::{self, Cursor, Write};

const CLIENT: &str = "e0a034ab68d8de18845420085db7295abcc835c4d7d993312ffcc2c90263e33c";
const SERVER: &str = "d5fe1367e269f839a0d11fd1a50ab8324f68a186e4e02be1d2852ddfa0ce0033";

fn link() -> String {
    format!(
        "botd-pair://NAS.example:7443?code=0000-0000-0000-0000&fp={}",
        "0".repeat(64)
    )
}

#[test]
fn invitation_requires_one_complete_code_pin_and_unambiguous_destination() {
    let raw = link();
    let invite = Invite::parse(&format!("{raw}&name=My%20server")).unwrap();
    assert_eq!(invite.address, "nas.example:7443");
    assert_eq!(address("[::1]:7443").unwrap(), "[::1]:7443");
    for bad in [
        "u@host:1",
        "a/b:1",
        "host",
        "host:0",
        "host:65536",
        "host:01",
        "::1:7443",
        "host :80",
    ] {
        assert!(address(bad).is_err());
    }
    for bad in [
        raw.split('&').next().unwrap().to_owned(),
        raw.replace("code=", "other="),
        raw.replace("0000-", ""),
        format!("{raw}&code=0000000000000000"),
        format!("{raw}&fp={}", "0".repeat(64)),
        format!("{raw}#suffix"),
        raw.replace("NAS", "user@NAS"),
        raw.replace("fp=", "fp=x"),
    ] {
        assert!(matches!(Invite::parse(&bad), Err(INVALID)));
    }
}

struct Wire {
    incoming: Cursor<Vec<u8>>,
    sent: Vec<u8>,
}
impl Read for Wire {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let n = buf.len().min(3);
        self.incoming.read(&mut buf[..n])
    }
}
impl Write for Wire {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        self.sent.write(buf)
    }
    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

fn hello() -> Value {
    json!({"type":"hello","server":"nas","protocol":1,"role":"observer",
        "log_id":"0190a000-0000-7000-8000-000000000001","heartbeat_ms":5000,
        "paired":{"proof":SERVER,"device":"botline","token":format!("bdt_{}", "a".repeat(64))}})
}

fn exchange(reply: Value) -> Result<Saved> {
    let mut incoming = vec![];
    send(&mut incoming, &reply).unwrap();
    let mut wire = Wire {
        incoming: Cursor::new(incoming),
        sent: vec![],
    };
    let result = Invite::parse(&link()).unwrap().exchange(&mut wire);
    let (frame, n) = super::super::next(&wire.sent).unwrap().unwrap();
    assert_eq!(wire.sent.len(), n);
    assert_eq!(
        frame,
        json!({"type":"hello","protocol":1,"client":"Botline desktop",
                            "pair":{"name":"botline","proof":CLIENT}})
    );
    result
}

#[test]
fn only_a_verified_pairing_reply_can_be_saved() {
    assert!(exchange(hello()).is_ok());
    for (path, value) in [
        ("/paired/proof", json!(CLIENT)),
        ("/paired/token", json!("invalid")),
        ("/paired/device", json!("local")),
        ("/role", json!("guest")),
        ("/log_id", json!("invalid")),
        ("/heartbeat_ms", json!(0)),
    ] {
        let mut frame = hello();
        *frame.pointer_mut(path).unwrap() = value;
        assert!(matches!(exchange(frame), Err(LOST)));
    }
    for frame in [json!(42), json!({}), json!("x".repeat(16385))] {
        assert!(matches!(exchange(frame), Err(LOST)));
    }
}

#[test]
fn saved_pairing_is_bound_to_address_server_log_and_role() {
    let saved = exchange(hello()).unwrap();
    let store = Credentials::memory();
    let data = serde_json::to_vec(&saved).unwrap();
    store.write_account(SERVICE, &saved.address, &data).unwrap();
    assert!(matches!(
        Invite::parse(&link()).unwrap().pair(store.clone()),
        Err(OCCUPIED)
    ));
    let restored = Saved::read(&saved.address, store.clone()).unwrap();
    store.write_account(SERVICE, "other:7443", &data).unwrap();
    assert!(matches!(Saved::read("other:7443", store), Err(STORE)));
    let mut frame = hello();
    frame["paired"] = Value::Null;
    assert!(restored.matches(&frame));
    for (key, value) in [
        ("role", "operator"),
        ("server", "other"),
        ("log_id", "0190a000-0000-7000-8000-000000000002"),
    ] {
        let mut changed = frame.clone();
        changed[key] = json!(value);
        assert!(!restored.matches(&changed));
    }
}
