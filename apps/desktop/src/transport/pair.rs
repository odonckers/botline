//! Explicit, one-use pairing on the pinned TLS connection. Keep pairing frames
//! off the UI channel. A successful pairing does not open the inventory.
use super::{Result, Wake, secure, send};
use ring::hmac;
use rune::credentials::Credentials;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::io::Read;
use std::sync::mpsc;
use std::time::Instant;
use zeroize::{Zeroize, Zeroizing};

const SERVICE: &str = "com.botline.desktop.paired.v1";
const INVALID: &str = "Paste a complete botd pairing link with a code and certificate fingerprint.";
const ADDRESS: &str = "Enter a host and port, such as nas.example:7443.";
const STORE: &str = "Unlock your system credential store and try again.";
const OCCUPIED: &str = "This address already has a pairing. Use Saved host to connect.";
const LOST: &str =
    "Pairing unconfirmed. Check devices on the host before using another invitation.";
const STORAGE_FAILED: &str =
    "Pairing may have succeeded but could not be saved. Check devices on the host.";
const NOT_FOUND: &str = "No pairing saved for this address. Check the port or choose Pair device.";

pub struct Invite {
    pub address: String,
    pub fingerprint: String,
    code: Zeroizing<Vec<u8>>,
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Saved {
    pub address: String,
    pub fingerprint: String,
    pub token: String,
    server: String,
    log_id: uuid::Uuid,
    role: String,
}

impl Drop for Saved {
    fn drop(&mut self) {
        self.token.zeroize();
    }
}

fn address(raw: &str) -> Result<String> {
    let (host, port) = raw.rsplit_once(':').ok_or(ADDRESS)?;
    let port = port
        .parse::<u16>()
        .ok()
        .filter(|n| *n > 0 && n.to_string() == port)
        .ok_or(ADDRESS)?;
    if let Some(ip) = host.strip_prefix('[').and_then(|s| s.strip_suffix(']')) {
        return ip
            .parse::<std::net::Ipv6Addr>()
            .map(|ip| format!("[{ip}]:{port}"))
            .map_err(|_| ADDRESS);
    }
    if host.len() > 253
        || host.split('.').any(|part| {
            part.is_empty()
                || part.len() > 63
                || part.starts_with('-')
                || part.ends_with('-')
                || !part.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
        })
    {
        return Err(ADDRESS);
    }
    Ok(format!("{}:{port}", host.to_ascii_lowercase()))
}

fn bytes(hex: &str) -> Option<[u8; 32]> {
    if hex.len() != 64 || !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let mut result = [0; 32];
    for (i, val) in result.iter_mut().enumerate() {
        *val = u8::from_str_radix(&hex[2 * i..2 * i + 2], 16).ok()?;
    }
    Some(result)
}

impl Invite {
    pub fn parse(raw: &str) -> Result<Self> {
        if raw.len() > 2048 || !raw.is_ascii() {
            return Err(INVALID);
        }
        let (target, fields) = raw
            .trim()
            .strip_prefix("botd-pair://")
            .and_then(|s| s.split_once('?'))
            .ok_or(INVALID)?;
        let address = address(target).map_err(|_| INVALID)?;
        let (mut code, mut pin, mut name) = (None, None, None);
        for field in fields.split('&') {
            let (key, value) = field.split_once('=').ok_or(INVALID)?;
            match key {
                "code" if code.is_none() => code = Some(value),
                "fp" if pin.is_none() => pin = Some(value),
                "name"
                    if name.is_none()
                        && !value.is_empty()
                        && value
                            .bytes()
                            .all(|b| b.is_ascii_alphanumeric() || b"-._~%".contains(&b)) =>
                {
                    name = Some(value)
                }
                _ => return Err(INVALID),
            }
        }
        let fingerprint = pin
            .filter(|p| bytes(p).is_some())
            .ok_or(INVALID)?
            .to_ascii_lowercase();
        let mut key = Zeroizing::new(Vec::with_capacity(16));
        for ch in code.ok_or(INVALID)?.bytes() {
            let ch = match ch.to_ascii_uppercase() {
                b'-' | b' ' => continue,
                b'O' => b'0',
                b'I' | b'L' => b'1',
                b => b,
            };
            if key.len() == 16 || !b"0123456789ABCDEFGHJKMNPQRSTVWXYZ".contains(&ch) {
                return Err(INVALID);
            }
            key.push(ch);
        }
        if key.len() != 16 {
            return Err(INVALID);
        }
        Ok(Self {
            address,
            fingerprint,
            code: key,
        })
    }

    pub fn start(self, wake: Option<Wake>) -> mpsc::Receiver<Result<Paired>> {
        let (tx, rx) = mpsc::channel();
        std::thread::spawn(move || {
            let _ = tx.send(self.pair(Credentials::system()));
            if let Some(wake) = wake {
                wake();
            }
        });
        rx
    }

    fn pair(self, store: Credentials) -> Result<Paired> {
        if store
            .read_account(SERVICE, &self.address)
            .map_err(|_| STORE)?
            .is_some()
        {
            return Err(OCCUPIED);
        }
        let mut stream = secure(&self.address, self.fingerprint.clone())?;
        let saved = self.exchange(&mut stream)?;
        drop(stream);
        let data = Zeroizing::new(serde_json::to_vec(&saved).map_err(|_| STORAGE_FAILED)?);
        if store
            .read_account(SERVICE, &self.address)
            .map_err(|_| STORAGE_FAILED)?
            .is_some()
        {
            return Err(STORAGE_FAILED);
        }
        store
            .write_account(SERVICE, &self.address, &data)
            .map_err(|_| STORAGE_FAILED)?;
        Ok(Paired {
            address: self.address,
            role: saved.role.clone(),
            persistent: store.is_persistent(),
        })
    }

    fn exchange(&self, stream: &mut (impl Read + std::io::Write)) -> Result<Saved> {
        let key = hmac::Key::new(hmac::HMAC_SHA256, &self.code);
        let pin = bytes(&self.fingerprint).ok_or(INVALID)?;
        let tag = hmac::sign(&key, &[b"botd-pair-client:".as_slice(), &pin].concat());
        let proof: String = tag.as_ref().iter().map(|b| format!("{b:02x}")).collect();
        send(
            stream,
            &json!({"type":"hello","protocol":1,"client":"Botline desktop",
            "pair":{"proof":proof,"name":"botline"}}),
        )
        .map_err(|_| LOST)?;
        let until = Instant::now() + super::CONNECT;
        let mut read = |mut buf: &mut [u8]| -> Result<()> {
            while !buf.is_empty() {
                if Instant::now() >= until {
                    return Err(LOST);
                }
                match stream.read(buf) {
                    Ok(0) => return Err(LOST),
                    Ok(n) => buf = &mut buf[n..],
                    Err(e)
                        if matches!(
                            e.kind(),
                            std::io::ErrorKind::WouldBlock
                                | std::io::ErrorKind::TimedOut
                                | std::io::ErrorKind::Interrupted
                        ) =>
                    {
                        continue;
                    }
                    Err(_) => return Err(LOST),
                }
            }
            Ok(())
        };
        let mut size = [0; 4];
        read(&mut size)?;
        let size = u32::from_be_bytes(size) as usize;
        if !(1..=16384).contains(&size) {
            return Err(LOST);
        }
        let mut data = Zeroizing::new(vec![0; size]);
        read(&mut data)?;
        let mut frame: Value = serde_json::from_slice(&data).map_err(|_| LOST)?;
        if frame["type"] == "error" && frame["code"] == "invalid_code" {
            return Err("Code rejected. Request a fresh invitation from the host.");
        }
        let paired = frame.get_mut("paired").ok_or(LOST)?.take();
        let proof = paired["proof"].as_str().and_then(bytes).ok_or(LOST)?;
        hmac::verify(
            &key,
            &[b"botd-pair-server:".as_slice(), &pin].concat(),
            &proof,
        )
        .map_err(|_| LOST)?;
        let device = paired["device"].as_str().ok_or(LOST)?;
        if device == "local"
            || !(1..=64).contains(&device.len())
            || !device
                .bytes()
                .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
        {
            return Err(LOST);
        }
        let saved = Saved {
            address: self.address.clone(),
            fingerprint: self.fingerprint.clone(),
            token: paired["token"].as_str().ok_or(LOST)?.to_owned(),
            server: frame["server"].as_str().ok_or(LOST)?.to_owned(),
            role: frame["role"].as_str().ok_or(LOST)?.to_owned(),
            log_id: serde_json::from_value(frame["log_id"].clone()).map_err(|_| LOST)?,
        };
        if !saved.valid(&self.address) || !saved.matches(&frame) {
            return Err(LOST);
        }
        Ok(saved)
    }
}

pub struct Paired {
    pub address: String,
    pub role: String,
    pub persistent: bool,
}

impl Saved {
    fn valid(&self, address: &str) -> bool {
        self.address == address
            && !self.server.is_empty()
            && !self.log_id.is_nil()
            && matches!(self.role.as_str(), "operator" | "observer")
            && bytes(&self.fingerprint).is_some()
            && self
                .token
                .strip_prefix("bdt_")
                .is_some_and(|t| bytes(t).is_some() && !t.bytes().any(|b| b.is_ascii_uppercase()))
    }

    pub(super) fn matches(&self, frame: &Value) -> bool {
        frame["type"] == "hello"
            && frame["protocol"] == 1
            && frame["server"] == self.server
            && frame["role"] == self.role
            && frame["log_id"] == self.log_id.to_string()
            && frame["paired"].is_null()
            && frame["heartbeat_ms"]
                .as_u64()
                .is_some_and(|n| (1..=86_400_000).contains(&n))
    }

    pub(super) fn read(raw: &str, store: Credentials) -> Result<Self> {
        let address = address(raw)?;
        let data = store
            .read_account(SERVICE, &address)
            .map_err(|_| STORE)?
            .ok_or(NOT_FOUND)?;
        let saved: Self = serde_json::from_slice(data.secret()).map_err(|_| STORE)?;
        if data.account() != address || !saved.valid(&address) {
            return Err(STORE);
        }
        Ok(saved)
    }
}

#[cfg(test)]
mod tests;
