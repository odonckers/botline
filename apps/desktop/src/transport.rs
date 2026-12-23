//! One connection per Link. Reconnects, subscription state and command outcomes
//! belong to the UI. Dropping a link must never replay pending commands.

pub mod pair;
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::crypto::{CryptoProvider, verify_tls12_signature, verify_tls13_signature};
use rustls::pki_types::{CertificateDer, ServerName, UnixTime};
use rustls::{ClientConfig, ClientConnection, DigitallySignedStruct, SignatureScheme, StreamOwned};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::fs;
use std::io::{self, Read, Write};
use std::net::{TcpStream, ToSocketAddrs};
use std::path::Path;
use std::sync::{Arc, OnceLock, mpsc};
use std::time::{Duration, Instant};

const MAX_FRAME: usize = 16 * 1024 * 1024;
const CONNECT: Duration = Duration::from_secs(10);
const POLL: Duration = Duration::from_millis(25);
const CLOSED: &str = "Connection lost. Check task state before retrying a command.";
const INVALID: &str = "The server sent an invalid botd frame.";
const CREDENTIALS: &str = "Check the credentials file, its permissions and the host alias.";
const ROUTE: &str = "Use a local socket or tls:<credentials path>#<alias>@<host>:<port>.";
const PIN: &str = "TLS verification failed. Check the server and paired certificate.";

type Result<T> = std::result::Result<T, &'static str>;
type Wake = Arc<dyn Fn() + Send + Sync>;

pub struct Link {
    pub tx: mpsc::Sender<Value>,
    pub rx: mpsc::Receiver<Value>,
    pub binding: Arc<OnceLock<[u8; 32]>>,
}

struct Inbox {
    frames: mpsc::SyncSender<Value>,
    wake: Option<Wake>,
    binding: Arc<OnceLock<[u8; 32]>>,
}

impl Inbox {
    fn emit(&self, frame: Value) -> Result<()> {
        self.frames.send(frame).map_err(|_| CLOSED)?;
        if let Some(wake) = &self.wake {
            wake();
        }
        Ok(())
    }
}

pub fn start(route: String, wake: Option<Wake>) -> Link {
    let (tx, commands) = mpsc::channel();
    // Apply backpressure when the UI isn't draining streamed messages.
    let (frames, rx) = mpsc::sync_channel(32);
    let binding = Arc::new(OnceLock::new());
    let inbox = Inbox {
        frames,
        wake,
        binding: binding.clone(),
    };
    std::thread::spawn(move || {
        if let Err(message) = connect(&route, commands, &inbox) {
            let _ = inbox.emit(json!({"type":"offline", "message":message}));
        }
    });
    Link { tx, rx, binding }
}

// Compare the route and exact credential in memory without passing the token
// to the UI. This is a continuity check, never an authentication mechanism.
fn binding(route: &str, pin: &str, token: &str) -> [u8; 32] {
    Sha256::new()
        .chain_update(route)
        .chain_update([0])
        .chain_update(pin)
        .chain_update([0])
        .chain_update(token)
        .finalize()
        .into()
}

fn connect(route: &str, commands: mpsc::Receiver<Value>, inbox: &Inbox) -> Result<()> {
    let mut hello = json!({"type":"hello", "protocol":1, "client":"Botline desktop"});
    if let Some(address) = route.strip_prefix("saved:") {
        let saved = pair::Saved::read(address, rune::credentials::Credentials::system())?;
        let stream = secure(&saved.address, saved.fingerprint.clone())?;
        let _ = inbox
            .binding
            .set(binding(route, &saved.fingerprint, &saved.token));
        hello["token"] = saved.token.clone().into();
        return session(stream, hello, commands, inbox, Some(&saved));
    }
    if let Some(tls) = route.strip_prefix("tls:") {
        let (path, target) = tls.rsplit_once('#').ok_or(ROUTE)?;
        let (alias, address) = target.split_once('@').ok_or(ROUTE)?;
        let (fingerprint, token) = credentials(Path::new(path), alias)?;
        let _ = inbox.binding.set(binding(route, &fingerprint, &token));
        let stream = secure(address, fingerprint)?;
        hello["token"] = token.into();
        return session(stream, hello, commands, inbox, None);
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::{FileTypeExt, MetadataExt};
        use std::os::unix::net::UnixStream;
        let path = Path::new(route);
        let bad = "Use a trusted local socket in a private directory owned by your account.";
        check_parents(path, true).map_err(|_| bad)?;
        let meta = path.symlink_metadata().map_err(|_| bad)?;
        if !meta.file_type().is_socket()
            || meta.uid() != rustix::process::geteuid().as_raw()
            || meta.mode() & 0o777 != 0o600
        {
            return Err(bad);
        }
        let stream =
            UnixStream::connect(path).map_err(|_| "Cannot connect to the local server.")?;
        stream.set_read_timeout(Some(POLL)).map_err(|_| CLOSED)?;
        stream
            .set_write_timeout(Some(CONNECT))
            .map_err(|_| CLOSED)?;
        let _ = inbox.binding.set(binding(route, "", ""));
        session(stream, hello, commands, inbox, None)
    }
    #[cfg(not(unix))]
    Err(ROUTE)
}

#[cfg(unix)]
fn check_parents(path: &Path, socket: bool) -> Result<()> {
    use std::os::unix::fs::MetadataExt;
    let uid = rustix::process::geteuid().as_raw();
    if !path.is_absolute()
        || path
            .components()
            .any(|c| c == std::path::Component::ParentDir)
    {
        return Err(ROUTE);
    }
    for (i, ancestor) in path.ancestors().skip(1).enumerate() {
        let meta = ancestor.symlink_metadata().map_err(|_| ROUTE)?;
        #[cfg(target_os = "macos")]
        if meta.is_symlink()
            && meta.uid() == 0
            && (ancestor == Path::new("/tmp") || ancestor == Path::new("/var"))
        {
            let real = Path::new("/private").join(ancestor.file_name().ok_or(ROUTE)?);
            if ancestor.canonicalize().map_err(|_| ROUTE)? == real {
                return check_parents(
                    &real.join(path.strip_prefix(ancestor).map_err(|_| ROUTE)?),
                    socket,
                );
            }
        }
        let trusted = (meta.uid() == 0 || meta.uid() == uid)
            && (meta.mode() & 0o022 == 0 || (meta.uid() == 0 && meta.mode() & 0o1000 != 0));
        if !meta.is_dir()
            || !trusted
            || (i == 0 && socket && (meta.uid() != uid || meta.mode() & 0o777 != 0o700))
        {
            return Err(ROUTE);
        }
    }
    Ok(())
}

// This file is only read. Windows users must restrict
// the local credentials file and directory to their account with NTFS ACLs.
fn credentials(path: &Path, alias: &str) -> Result<(String, String)> {
    let mut options = fs::OpenOptions::new();
    options.read(true);
    #[cfg(unix)]
    {
        use rustix::fs::OFlags;
        use std::os::unix::fs::OpenOptionsExt;
        check_parents(path, false).map_err(|_| CREDENTIALS)?;
        options.custom_flags((OFlags::NOFOLLOW | OFlags::NONBLOCK).bits() as i32);
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        use std::path::{Component, Prefix};
        if !path.is_absolute()
            || !matches!(path.components().next(), Some(Component::Prefix(p)) if matches!(p.kind(), Prefix::Disk(_)))
        {
            return Err(CREDENTIALS);
        }
        for item in path.ancestors() {
            let meta = item.symlink_metadata().map_err(|_| CREDENTIALS)?;
            if meta.file_attributes() & 0x400 != 0 {
                // FILE_ATTRIBUTE_REPARSE_POINT
                return Err(CREDENTIALS);
            }
        }
    }
    let file = options.open(path).map_err(|_| CREDENTIALS)?;
    let meta = file.metadata().map_err(|_| CREDENTIALS)?;
    if !meta.is_file() || meta.len() > 1024 * 1024 || alias.is_empty() {
        return Err(CREDENTIALS);
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::MetadataExt;
        if meta.uid() != rustix::process::geteuid().as_raw() || meta.mode() & 0o077 != 0 {
            return Err(CREDENTIALS);
        }
    }
    let mut text = String::new();
    file.take(1024 * 1024 + 1)
        .read_to_string(&mut text)
        .map_err(|_| CREDENTIALS)?;
    let doc = text
        .parse::<toml_edit::DocumentMut>()
        .map_err(|_| CREDENTIALS)?;
    let entry = doc
        .get("hosts")
        .and_then(|h| h.get(alias))
        .ok_or(CREDENTIALS)?;
    let field = |key: &str| {
        entry
            .get(key)
            .and_then(toml_edit::Item::as_str)
            .ok_or(CREDENTIALS)
    };
    let pin = field("fingerprint")?;
    let token = field("token")?;
    if pin.len() != 64
        || !pin.bytes().all(|c| c.is_ascii_hexdigit())
        || field("device")?.is_empty()
        || !token.strip_prefix("bdt_").is_some_and(|s| {
            s.len() == 64
                && s.bytes()
                    .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase())
        })
    {
        return Err(CREDENTIALS);
    }
    Ok((pin.to_ascii_lowercase(), token.to_owned()))
}

// Like botd-client, trust the exact paired leaf instead of the public Web PKI.
// Rustls still verifies the handshake signature against that leaf's key.
#[derive(Debug)]
struct Pinned(String, Arc<CryptoProvider>);

impl ServerCertVerifier for Pinned {
    fn verify_server_cert(
        &self,
        leaf: &CertificateDer<'_>,
        _: &[CertificateDer<'_>],
        _: &ServerName<'_>,
        _: &[u8],
        _: UnixTime,
    ) -> std::result::Result<ServerCertVerified, rustls::Error> {
        if format!("{:x}", Sha256::digest(leaf.as_ref())) != self.0 {
            return Err(rustls::Error::General(PIN.into()));
        }
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        sig: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        verify_tls12_signature(
            message,
            cert,
            sig,
            &self.1.signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        sig: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        verify_tls13_signature(
            message,
            cert,
            sig,
            &self.1.signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.1.signature_verification_algorithms.supported_schemes()
    }
}

fn secure(address: &str, fingerprint: String) -> Result<StreamOwned<ClientConnection, TcpStream>> {
    let (host, port) = address.rsplit_once(':').ok_or(ROUTE)?;
    let host = host.trim_start_matches('[').trim_end_matches(']');
    let name = ServerName::try_from(host.to_owned()).map_err(|_| ROUTE)?;
    let port = port.parse::<u16>().map_err(|_| ROUTE)?;
    // Explicit ring backend for these desktop targets. It offers classical key exchange.
    #[allow(deprecated)]
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let config = ClientConfig::builder_with_provider(provider.clone())
        .with_protocol_versions(&[&rustls::version::TLS13])
        .map_err(|_| PIN)?
        .dangerous()
        .with_custom_certificate_verifier(Arc::new(Pinned(fingerprint, provider)))
        .with_no_client_auth();
    let mut tls = ClientConnection::new(Arc::new(config), name).map_err(|_| PIN)?;
    let unavailable = "Cannot reach the paired server.";
    let until = Instant::now() + CONNECT;
    let mut socket = (host, port)
        .to_socket_addrs()
        .map_err(|_| unavailable)?
        .find_map(|addr| {
            TcpStream::connect_timeout(&addr, until.saturating_duration_since(Instant::now())).ok()
        })
        .ok_or(unavailable)?;
    socket.set_read_timeout(Some(CONNECT)).map_err(|_| CLOSED)?;
    socket
        .set_write_timeout(Some(CONNECT))
        .map_err(|_| CLOSED)?;
    tls.complete_io(&mut socket).map_err(|_| PIN)?;
    socket.set_read_timeout(Some(POLL)).map_err(|_| CLOSED)?;
    Ok(StreamOwned::new(tls, socket))
}

fn send(stream: &mut impl Write, frame: &Value) -> Result<()> {
    let mut data = vec![0; 4];
    serde_json::to_writer(&mut data, frame).map_err(|_| INVALID)?;
    let size = data.len() - 4;
    if size > MAX_FRAME {
        return Err("Outgoing frame exceeds the botd limit.");
    }
    data[..4].copy_from_slice(&(size as u32).to_be_bytes());
    stream
        .write_all(&data)
        .and_then(|_| stream.flush())
        .map_err(|_| CLOSED)
}

// A timeout can arrive anywhere, including halfway through a length prefix.
// Never discard a partial frame or allocate from an unchecked length.
fn next(bytes: &[u8]) -> Result<Option<(Value, usize)>> {
    let Some(header) = bytes.first_chunk::<4>() else {
        return Ok(None);
    };
    let len = u32::from_be_bytes(*header) as usize;
    if !(1..=MAX_FRAME).contains(&len) {
        return Err(INVALID);
    }
    let Some(body) = bytes.get(4..4 + len) else {
        return Ok(None);
    };
    Ok(Some((
        serde_json::from_slice(body).map_err(|_| INVALID)?,
        len + 4,
    )))
}

fn allowed(frame: &Value, operator: bool) -> bool {
    match frame["type"].as_str() {
        Some("credit") => true,
        Some("request") => {
            operator
                || match frame["body"]["method"].as_str() {
                    Some(
                        "subscribe" | "unsubscribe" | "list_contacts" | "resolve_contact"
                        | "read_task" | "item_output" | "inspect_turn" | "list_devices",
                    ) => true,
                    Some("describe_server") => frame["body"]["project"].is_null(),
                    _ => false,
                }
        }
        _ => false,
    }
}

fn session(
    mut stream: impl Read + Write,
    hello: Value,
    commands: mpsc::Receiver<Value>,
    inbox: &Inbox,
    saved: Option<&pair::Saved>,
) -> Result<()> {
    send(&mut stream, &hello)?;
    drop(hello);
    let mut sent = Instant::now();
    let mut heard = sent;
    let mut connected = false;
    let mut operator = false;
    let mut beat = CONNECT;
    let mut pending = Vec::new();
    let mut buf = [0; 16384];
    loop {
        if heard.elapsed() >= if connected { beat * 3 } else { CONNECT } {
            return Err("The server stopped responding.");
        }
        if !connected {
            // Commands never cross the handshake boundary, even on a slow route.
            match commands.try_recv() {
                Err(mpsc::TryRecvError::Disconnected) => return Ok(()),
                Ok(_) => return Err("Wait for the server to finish connecting."),
                Err(mpsc::TryRecvError::Empty) => (),
            }
        } else {
            // Bound each batch so command traffic cannot starve reads.
            for _ in 0..32 {
                let frame = match commands.try_recv() {
                    Ok(frame) => frame,
                    Err(mpsc::TryRecvError::Empty) => break,
                    Err(mpsc::TryRecvError::Disconnected) => return Ok(()),
                };
                if !allowed(&frame, operator) {
                    inbox.emit(json!({"type":"error", "id":frame["id"], "code":"forbidden",
                        "message":"This connection cannot send that request."}))?;
                    continue;
                }
                send(&mut stream, &frame)?;
                sent = Instant::now();
            }
            if sent.elapsed() >= beat {
                send(&mut stream, &json!({"type":"heartbeat"}))?;
                sent = Instant::now();
            }
        }
        match stream.read(&mut buf) {
            Ok(0) => return Err(CLOSED),
            Ok(n) => pending.extend_from_slice(&buf[..n]),
            Err(e)
                if matches!(
                    e.kind(),
                    io::ErrorKind::WouldBlock
                        | io::ErrorKind::TimedOut
                        | io::ErrorKind::Interrupted
                ) =>
            {
                continue;
            }
            Err(_) => return Err(CLOSED),
        }
        let mut used = 0;
        while let Some((frame, len)) = next(&pending[used..])? {
            used += len;
            heard = Instant::now();
            if !connected {
                if frame["type"] != "hello"
                    || frame["protocol"] != 1
                    || !frame["log_id"].is_string()
                    || !frame["server"].is_string()
                    || !frame["paired"].is_null()
                {
                    return Err("Server handshake refused. Check pairing and protocol version.");
                }
                if saved.is_some_and(|identity| !identity.matches(&frame)) {
                    return Err(
                        "The paired host, history or role changed. Check this device on the host.",
                    );
                }
                operator = match frame["role"].as_str() {
                    Some("operator") => true,
                    Some("observer") => false,
                    _ => return Err("An operator or observer connection is required."),
                };
                let interval = frame["heartbeat_ms"]
                    .as_u64()
                    .filter(|v| (1..=86_400_000).contains(v))
                    .ok_or(INVALID)?;
                beat = Duration::from_millis(interval);
                connected = true;
            } else {
                match frame["type"].as_str() {
                    Some("heartbeat") => continue,
                    Some("error") if frame["id"].is_null() => return Err(CLOSED),
                    Some(
                        "error" | "response" | "snapshot" | "delta" | "event" | "resync"
                        | "notification",
                    ) => (),
                    _ => return Err(INVALID),
                }
            }
            inbox.emit(frame)?;
        }
        pending.drain(..used);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reconnect_binding_changes_with_the_route_certificate_or_credential() {
        let original = binding("saved:host", "pin", "token");
        assert_eq!(original, binding("saved:host", "pin", "token"));
        assert_ne!(original, binding("saved:other", "pin", "token"));
        assert_ne!(original, binding("saved:host", "new", "token"));
        assert_ne!(original, binding("saved:host", "pin", "other"));
        assert_ne!(binding("/a", "", ""), binding("/b", "", ""));
    }

    #[test]
    fn partial_and_coalesced_frames_keep_their_boundaries() {
        let mut data = Vec::new();
        let first = json!({"type":"delta","text":"café 🪴"});
        send(&mut data, &first).unwrap();
        for n in 0..data.len() {
            assert_eq!(next(&data[..n]).unwrap(), None);
        }
        let second = json!({"type":"heartbeat"});
        send(&mut data, &second).unwrap();
        let (frame, n) = next(&data).unwrap().unwrap();
        assert_eq!(frame, first);
        assert_eq!(next(&data[n..]).unwrap().unwrap().0, second);
        assert!(next(&[0; 4]).is_err());
        assert!(next(&((MAX_FRAME + 1) as u32).to_be_bytes()).is_err());
        assert!(next(&[0, 0, 0, 1, b'{']).is_err());
    }

    #[test]
    fn observers_may_read_but_not_command_or_select_unknown_methods() {
        let request = |method| json!({"type":"request","id":1,"body":{"method":method}});
        for method in ["subscribe", "unsubscribe", "read_task", "list_contacts"] {
            assert!(allowed(&request(method), false));
        }
        for method in [
            "thread_command",
            "submit_task",
            "configure",
            "future_method",
        ] {
            assert!(!allowed(&request(method), false));
        }
        assert!(allowed(&request("thread_command"), true));
        assert!(allowed(&json!({"type":"credit"}), false));
        assert!(!allowed(&json!({"type":"hello"}), true));
    }

    #[cfg(unix)]
    #[test]
    fn local_route_is_private_and_observer_writes_never_reach_the_wire() {
        use std::os::unix::fs::{DirBuilderExt, PermissionsExt};
        use std::os::unix::net::UnixListener;
        use std::time::SystemTime;
        let stamp = SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = Path::new("/tmp").join(format!("botline-{}-{stamp}", std::process::id()));
        fs::DirBuilder::new().mode(0o700).create(&dir).unwrap();
        let path = dir.join("server.sock");
        let listener = UnixListener::bind(&path).unwrap();
        fs::set_permissions(&path, fs::Permissions::from_mode(0o660)).unwrap();
        let route = path.to_str().unwrap().to_owned();
        let wait = Duration::from_secs(3);
        let refused = start(route.clone(), None);
        assert_eq!(refused.rx.recv_timeout(wait).unwrap()["type"], "offline");
        fs::set_permissions(&path, fs::Permissions::from_mode(0o600)).unwrap();
        let link = start(route, None);
        let hello = json!({"type":"hello","server":"test","protocol":1,"role":"observer",
                          "log_id":"0190a000-0000-7000-8000-000000000000","heartbeat_ms":500});
        listener.set_nonblocking(true).unwrap();
        let end = Instant::now() + wait;
        let mut server = loop {
            match listener.accept() {
                Ok((server, _)) => break server,
                Err(e) if e.kind() == io::ErrorKind::WouldBlock && Instant::now() < end => {
                    std::thread::sleep(POLL)
                }
                Err(e) => panic!("local connection failed: {e}"),
            }
        };
        // BSD sockets can inherit the listener's nonblocking flag on accept.
        // Wait for the client to close before asserting EOF, bounded by the timeout.
        server.set_nonblocking(false).unwrap();
        server.set_read_timeout(Some(wait)).unwrap();
        let mut receive = || {
            let mut header = [0; 4];
            server.read_exact(&mut header).unwrap();
            let mut body = vec![0; u32::from_be_bytes(header) as usize];
            server.read_exact(&mut body).unwrap();
            serde_json::from_slice::<Value>(&body).unwrap()
        };
        let first = receive();
        assert_eq!(first["type"], "hello");
        assert!(first.get("token").is_none());
        send(&mut server, &hello).unwrap();
        assert_eq!(link.rx.recv_timeout(wait).unwrap(), hello);
        link.tx
            .send(json!({"type":"request","id":7,"body":{"method":"thread_command"}}))
            .unwrap();
        let denied = link.rx.recv_timeout(wait).unwrap();
        assert_eq!(denied["code"], "forbidden");
        assert_eq!(denied["id"], 7);
        drop(link.tx);
        let mut byte = [0];
        assert_eq!(server.read(&mut byte).unwrap(), 0);
        drop(server);
        drop(listener);
        fs::remove_file(path).unwrap();
        fs::remove_dir(dir).unwrap();
    }
}
