//! One authenticated connection and two views. Only explicit UI actions send commands.
use crate::transport::{self, Link};
use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::HashSet;
use std::sync::{Arc, mpsc::TryRecvError};
use uuid::Uuid;

#[derive(Clone, Debug, Deserialize, PartialEq)]
pub struct Bot {
    pub id: String,
    pub name: String,
    #[serde(
        default,
        rename = "standing_thread",
        deserialize_with = "optional_thread"
    )]
    pub standing: String,
}

fn optional_thread<'de, D: serde::Deserializer<'de>>(d: D) -> Result<String, D::Error> {
    Ok(Option::<String>::deserialize(d)?.unwrap_or_default())
}

struct Lookup {
    call: u64,
    contact: Bot,
    subscription: u64,
    message: Option<String>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct Task {
    pub id: String,
    pub title: String,
    pub phase: String,
    #[serde(default)]
    pub doing: String,
    pub threads: Vec<String>,
    pub needs_user: bool,
    pub(crate) bot: String,
}

#[derive(Clone, Debug)]
pub struct Message {
    pub author: String,
    pub text: String,
    pub streaming: bool,
    pub(crate) item: String,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Approval {
    pub id: String,
    pub title: String,
    pub detail: String,
    turn: String,
}

#[derive(Default)]
struct View {
    subscription: u64,
    sequence: Option<u64>,
    snapshot: Option<Value>,
}

// One explicit reconnect can restore a location, never a transcript, a
// confirmation, or a command. Leaving the workspace discards it entirely.
struct Location {
    binding: [u8; 32],
    server: String,
    log: Uuid,
    role: String,
    sequence: u64,
    bot: String,
    thread: String,
    task: Option<String>,
}

#[derive(Default)]
pub struct Session {
    pub wake: Option<Arc<dyn Fn() + Send + Sync>>,
    pub connected: bool,
    pub live: bool,
    pub status: String,
    pub role: String,
    pub error: String,
    pub notice: String,
    pub busy: bool,
    pub bots: Vec<Bot>,
    pub tasks: Vec<Task>,
    pub messages: Vec<Message>,
    pub approvals: Vec<Approval>,
    pub bot: String,
    pub thread: String,
    link: Option<Link>,
    log: Option<Uuid>,
    high_water: u64,
    resume: Option<Location>,
    next: u64,
    shell: View,
    chat: View,
    all_tasks: Vec<Task>,
    pending: Option<u64>,
    answered: HashSet<String>,
    spent: u32,
    behind: bool,
    paired: bool,
    pub(crate) server: String,
    directory: Option<u64>,
    lookup: Option<Lookup>,
}

impl Session {
    pub fn connect(&mut self, route: String) {
        self.stop("");
        self.paired = route.starts_with("tls:") || route.starts_with("saved:");
        self.status = "Connecting…".into();
        self.link = Some(transport::start(route, self.wake.clone()));
        self.connected = true;
    }

    pub fn disconnect(&mut self) {
        self.stop("");
        self.resume = None;
    }

    fn location(&self) -> Option<Location> {
        if !self.live || self.thread.is_empty() || self.server.is_empty() {
            return None;
        }
        let task = if self.thread == self.standing() {
            None
        } else {
            Some(self.owner(&self.thread)?.to_owned())
        };
        Some(Location {
            binding: *self.link.as_ref()?.binding.get()?,
            server: self.server.clone(),
            log: self.log?,
            sequence: self.high_water,
            role: self.role.clone(),
            bot: self.bot.clone(),
            thread: self.thread.clone(),
            task,
        })
    }

    fn stop(&mut self, reason: &str) {
        let wake = self.wake.take();
        let error = if self.pending.is_some() {
            "Command outcome unknown. Check the thread before repeating it."
        } else if self.busy {
            "Message not sent. Contact verification stopped."
        } else {
            reason
        };
        let resume = self.resume.take().or_else(|| self.location());
        *self = Self {
            wake,
            resume,
            status: "Disconnected".into(),
            error: error.into(),
            ..Self::default()
        };
    }

    /// Bound work per paint. Never act on a partial drain of queued frames.
    pub fn poll(&mut self) -> bool {
        self.behind = false;
        for i in 0..256 {
            let Some(link) = &self.link else {
                return i != 0;
            };
            match link.rx.try_recv() {
                Ok(frame) => self.receive(frame),
                Err(TryRecvError::Empty) => return i != 0,
                Err(TryRecvError::Disconnected) => {
                    self.stop("Connection closed.");
                    return true;
                }
            }
        }
        self.behind = true;
        if let Some(wake) = &self.wake {
            wake();
        }
        true
    }

    fn transmit(&mut self, frame: Value) -> bool {
        if self.link.as_ref().is_some_and(|l| l.tx.send(frame).is_ok()) {
            true
        } else {
            self.stop("Connection closed.");
            false
        }
    }

    fn request(&mut self, body: Value) -> bool {
        self.next += 1;
        self.transmit(json!({"type":"request", "id":self.next, "body":body}))
    }

    // A subscription and its initial call share an ID. IDs never repeat on a link.
    fn subscribe(&mut self, shell: bool, ended: bool) {
        let old = if shell {
            self.shell.subscription
        } else {
            self.chat.subscription
        };
        if old != 0 && !ended && !self.request(json!({"method":"unsubscribe", "subscription":old}))
        {
            return;
        }
        if shell {
            self.live = false;
            // A gap may have removed the current task or changed its ownership.
            self.bots.clear();
            self.tasks.clear();
            self.all_tasks.clear();
            self.thread.clear();
            self.subscribe(false, false);
            if self.link.is_none() {
                return;
            }
        }
        let id = self.next + 1;
        let target = if shell {
            self.shell = View {
                subscription: id,
                ..View::default()
            };
            self.status = "Loading bots…".into();
            json!({"kind":"shell"})
        } else {
            self.messages.clear();
            self.approvals.clear();
            self.notice.clear();
            self.spent = 0;
            self.chat = View::default();
            if self.thread.is_empty() {
                return;
            }
            self.chat.subscription = id;
            json!({"kind":"thread","thread":self.thread})
        };
        // The local operator shell already contains management inventory. Paired
        // operators must explicitly request the administrative subscription.
        let request = if shell && self.paired && self.role == "operator" {
            json!({"method":"subscribe_management","subscription":id})
        } else {
            json!({"method":"subscribe","subscription":id,"target":target})
        };
        if self.request(request) && !shell {
            self.transmit(json!({"type":"credit","subscription":id,"frames":256}));
        }
    }

    fn select_bot(&mut self, id: &str) {
        self.select_tab(id, None);
    }

    pub fn select_tab(&mut self, id: &str, previous: Option<(String, String)>) {
        if !self.live {
            return;
        }
        let Some(bot) = self.bots.iter().find(|b| b.id == id) else {
            return;
        };
        self.bot = id.to_owned();
        self.thread = bot.standing.clone();
        self.filter_tasks();
        if self.role == "observer" {
            self.thread.clear();
            self.subscribe(false, false);
            if self.connected && !self.standing().is_empty() {
                self.resolve(None);
            }
            return;
        }
        if let Some((task, thread)) = previous
            && self.owner(&thread) == Some(&task)
        {
            self.thread = thread;
        }
        self.subscribe(false, false);
    }

    pub fn select_thread(&mut self, id: &str) {
        if self.role == "observer" {
            if !id.is_empty() && self.standing() == id {
                self.select_bot(&self.bot.clone());
            }
            return;
        }
        if self.live && !id.is_empty() && (self.standing() == id || self.owner(id).is_some()) {
            self.thread = id.to_owned();
            self.subscribe(false, false);
        }
    }

    fn standing(&self) -> &str {
        self.bots
            .iter()
            .find(|b| b.id == self.bot)
            .map_or("", |b| &b.standing)
    }

    fn owner(&self, id: &str) -> Option<&str> {
        self.tasks
            .iter()
            .find(|t| t.threads.iter().any(|i| i == id))
            .map(|t| t.id.as_str())
    }

    fn filter_tasks(&mut self) {
        self.tasks = self
            .all_tasks
            .iter()
            .filter(|t| t.bot == self.bot)
            .cloned()
            .collect();
        self.tasks.sort_by_key(|t| !t.needs_user);
    }

    fn writable(&self) -> bool {
        self.live
            && self.role == "operator"
            && !self.busy
            && !self.behind
            && self
                .chat
                .snapshot
                .as_ref()
                .is_some_and(|t| t["archived"] == false)
    }

    pub fn can_send(&self) -> bool {
        self.writable() && !self.thread.is_empty() && self.thread == self.standing()
    }

    pub fn can_decide(&self) -> bool {
        self.writable() && !self.approvals.is_empty()
    }

    pub fn send(&mut self, text: &str) -> bool {
        if !self.can_send() || text.trim().is_empty() {
            return false;
        }
        let target = self.chat.subscription;
        self.poll();
        if target != self.chat.subscription || !self.can_send() {
            return false;
        }
        if self.paired {
            return self.resolve(Some(text.to_owned()));
        }
        self.message(text)
    }

    fn message(&mut self, text: &str) -> bool {
        self.command(json!({
            "type":"send_message", "turn":Uuid::now_v7().to_string(),
            "item":Uuid::now_v7().to_string(), "message":{"text":text}
        }))
    }

    fn resolve(&mut self, message: Option<String>) -> bool {
        let Some(bot) = self.bots.iter().find(|b| b.id == self.bot) else {
            return false;
        };
        let address = format!("{}@{}", bot.name, self.server);
        self.busy = message.is_some();
        self.lookup = Some(Lookup {
            call: self.next + 1,
            contact: bot.clone(),
            subscription: self.chat.subscription,
            message,
        });
        self.request(json!({"method":"resolve_contact","address":address}))
    }

    fn resolved(&mut self, body: &Value) {
        let Some(check) = self.lookup.take() else {
            return;
        };
        self.busy = false;
        let entry = body["entries"]
            .as_array()
            .filter(|v| v.len() == 1 && body["kind"] == "contacts")
            .and_then(|v| serde_json::from_value::<Bot>(v[0].clone()).ok());
        if entry.as_ref() != Some(&check.contact)
            || self.bot != check.contact.id
            || self.chat.subscription != check.subscription
            || !self.bots.contains(&check.contact)
        {
            self.error = "Contact unavailable or changed. No message sent.".into();
            return;
        }
        if let Some(message) = check.message {
            if self.can_send() && self.thread == check.contact.standing {
                self.message(&message);
            } else {
                self.error = "The active conversation changed. No message sent.".into();
            }
        } else if self.live && self.role == "observer" {
            self.thread = check.contact.standing;
            self.subscribe(false, false);
        }
    }

    pub fn decide(&mut self, id: &str, allow: bool) -> bool {
        if !self.can_decide() {
            return false;
        }
        let Some(review) = self.approvals.iter().find(|a| a.id == id).cloned() else {
            return false;
        };
        let target = self.chat.subscription;
        self.poll();
        if !self.can_decide()
            || self.chat.subscription != target
            || !self.approvals.contains(&review)
        {
            return false;
        }
        if self.command(json!({
            "type":"answer_request", "request":id,
            "answer":{"kind":"choose","option":if allow { "allow" } else { "deny" }}
        })) {
            self.answered.insert(id.to_owned());
            self.approvals.retain(|a| a.id != id);
            return true;
        }
        false
    }

    fn command(&mut self, command: Value) -> bool {
        self.error.clear();
        self.pending = Some(self.next + 1);
        self.busy = true;
        self.request(json!({
            "method":"thread_command", "thread":self.thread,
            "command_id":Uuid::now_v7().to_string(), "command":command
        }))
    }

    fn receive(&mut self, frame: Value) {
        let kind = frame["type"].as_str().unwrap_or_default();
        match kind {
            "offline" => self.stop(frame["message"].as_str().unwrap_or("Connection closed.")),
            "hello" => {
                if !self.role.is_empty()
                    || frame["protocol"] != 1
                    || !matches!(frame["role"].as_str(), Some("operator" | "observer"))
                {
                    self.stop("This connection does not support the bot workspace.");
                    return;
                }
                self.role = frame["role"].as_str().unwrap().to_owned();
                self.server = frame["server"].as_str().unwrap_or_default().to_owned();
                self.log = frame["log_id"]
                    .as_str()
                    .and_then(|v| Uuid::parse_str(v).ok())
                    .filter(|v| !v.is_nil());
                self.high_water = frame["high_water"].as_u64().unwrap_or(0);
                if let Some(loc) = &self.resume
                    && (self.link.as_ref().and_then(|link| link.binding.get())
                        != Some(&loc.binding)
                        || self.server != loc.server
                        || self.log != Some(loc.log)
                        || self.role != loc.role
                        || self.high_water < loc.sequence)
                {
                    self.stop(
                        "Host, account or history changed. Choose Change host to start over.",
                    );
                    return;
                }
                if self.role == "observer" {
                    self.status = "Loading public contacts…".into();
                    self.directory = Some(self.next + 1);
                    self.request(json!({"method":"list_contacts"}));
                } else {
                    self.subscribe(true, false);
                }
            }
            "error" | "response" => {
                let Some(id) = frame["id"].as_u64() else {
                    self.stop("Connection refused.");
                    return;
                };
                if self.directory == Some(id) {
                    self.directory = None;
                    if kind != "response" || frame["body"]["kind"] != "contacts" {
                        self.stop("Public contacts unavailable.");
                        return;
                    }
                    // A directory never acquires tasks or decisions from the shell.
                    self.inventory(
                        json!({"kind":"shell","bots":frame["body"]["entries"],
                        "tasks":[],"decisions":[]}),
                        None,
                    );
                } else if self.lookup.as_ref().is_some_and(|check| check.call == id) {
                    self.resolved(if kind == "response" {
                        &frame["body"]
                    } else {
                        &Value::Null
                    });
                } else if Some(id) == self.pending {
                    if kind == "error" || frame["body"]["kind"] != "outcome" {
                        self.stop("Command failed.");
                        return;
                    }
                    self.pending = None;
                    self.busy = false;
                    match frame["body"]["result"].as_str() {
                        Some("accepted") => (),
                        Some("rejected") => {
                            self.error = "Command refused. Check the current thread.".into()
                        }
                        _ => self
                            .stop("Command outcome unknown. Check the thread before repeating it."),
                    }
                } else if id != 0
                    && (id == self.shell.subscription || id == self.chat.subscription)
                    && (kind == "error"
                        || frame["body"]["kind"] != "subscribed"
                        || frame["body"]["resumed"] != false)
                {
                    self.stop("Subscription refused. Check access and reconnect.");
                }
            }
            "snapshot" | "event" | "resync" | "delta" => {
                let Some(id) = frame["subscription"].as_u64().filter(|n| *n != 0) else {
                    return;
                };
                let shell = id == self.shell.subscription;
                if !shell && id != self.chat.subscription {
                    return;
                }
                let view = if shell { &self.shell } else { &self.chat };
                let seq = frame["sequence"].as_u64();
                self.high_water = self.high_water.max(seq.unwrap_or(0));
                match kind {
                    "delta" if !shell => self.delta(&frame["delta"]),
                    "resync" => self.subscribe(shell, true),
                    "event" => {
                        if view.snapshot.is_none()
                            || seq.is_none()
                            || seq <= view.sequence
                            || frame["previous"].as_u64() != view.sequence
                        {
                            self.subscribe(shell, false);
                        } else if shell && frame["body"]["kind"] == "shell" {
                            self.shell_event(&frame["body"], seq);
                        } else {
                            // Durable thread changes replace transient text and open requests.
                            // Re-read the bounded transcript window instead of guessing at a fold.
                            self.subscribe(shell, false);
                        }
                    }
                    "snapshot" => {
                        if view.snapshot.is_some()
                            || (!frame["sequence"].is_null() && seq.is_none())
                        {
                            self.stop("Invalid snapshot sequence.");
                        } else if shell {
                            self.inventory(frame["body"].clone(), seq);
                        } else {
                            self.transcript(&frame["body"], seq);
                        }
                    }
                    _ => (),
                }
            }
            _ => (),
        }
    }

    fn shell_event(&mut self, body: &Value, seq: Option<u64>) {
        let Some(changes) = body["changes"].as_array() else {
            self.subscribe(true, false);
            return;
        };
        let mut snapshot = self.shell.snapshot.take().unwrap();
        for change in changes {
            let (rows, key, field, add) = match change["kind"].as_str() {
                Some("bot_upserted") => ("bots", "id", "bot", true),
                Some("bot_removed") => ("bots", "id", "bot", false),
                Some("task_upserted") => ("tasks", "id", "task", true),
                Some("task_removed") => ("tasks", "id", "task", false),
                Some("decision_opened") => ("decisions", "request", "decision", true),
                Some("decision_closed") => ("decisions", "request", "request", false),
                Some(
                    "thread_upserted"
                    | "project_upserted"
                    | "project_removed"
                    | "agent_decision_opened"
                    | "agent_decision_closed",
                ) => continue,
                _ => {
                    self.subscribe(true, false);
                    return;
                }
            };
            let row = &change[field];
            let id = if add { &row[key] } else { row };
            let Some(items) = snapshot[rows].as_array_mut().filter(|_| id.is_string()) else {
                self.subscribe(true, false);
                return;
            };
            items.retain(|r| r[key] != *id);
            if add {
                items.push(row.clone());
            }
        }
        self.inventory(snapshot, seq);
    }

    fn inventory(&mut self, body: Value, seq: Option<u64>) {
        let (Ok(bots), Ok(tasks)) = (
            serde_json::from_value::<Vec<Bot>>(body["bots"].clone()),
            serde_json::from_value::<Vec<Task>>(body["tasks"].clone()),
        ) else {
            self.stop("Invalid bot inventory.");
            return;
        };
        let mut ids = HashSet::new();
        let mut threads = HashSet::new();
        let mut jobs = HashSet::new();
        if body["kind"] != "shell"
            || !body["decisions"].is_array()
            || bots.iter().any(|b| {
                b.id.is_empty()
                    || !ids.insert(&b.id)
                    || (!b.standing.is_empty() && !threads.insert(&b.standing))
            })
            || tasks.iter().any(|t| {
                t.id.is_empty()
                    || !jobs.insert(&t.id)
                    || t.threads.iter().any(|i| i.is_empty() || !threads.insert(i))
            })
        {
            self.stop("Inconsistent bot inventory.");
            return;
        }
        self.shell.snapshot = Some(body);
        self.shell.sequence = seq;
        self.live = true;
        self.status = "Connected".into();
        let previous_owner = self.owner(&self.thread).map(str::to_owned);
        self.bots = bots;
        self.all_tasks = tasks;
        if let Some(loc) = &self.resume {
            let bot = self.bots.iter().find(|b| b.id == loc.bot);
            let owned = match &loc.task {
                Some(task) => self
                    .all_tasks
                    .iter()
                    .any(|t| t.bot == loc.bot && &t.id == task && t.threads.contains(&loc.thread)),
                None => bot.is_some_and(|b| b.standing == loc.thread),
            };
            if bot.is_none() || !owned {
                self.stop("The previous thread is unavailable. Choose Change host to start over.");
                return;
            }
            let loc = self.resume.take().unwrap();
            self.select_tab(&loc.bot, loc.task.map(|task| (task, loc.thread)));
            return;
        }
        if self.bots.is_empty() {
            self.bot.clear();
            self.thread.clear();
            self.tasks.clear();
            self.subscribe(false, false);
            return;
        }
        if !self.bots.iter().any(|b| b.id == self.bot) {
            self.select_bot(&self.bots[0].id.clone());
            return;
        }
        self.filter_tasks();
        if (self.thread != self.standing() && self.owner(&self.thread).is_none())
            || previous_owner.as_deref() != self.owner(&self.thread)
        {
            self.thread = self.standing().to_owned();
            self.subscribe(false, false);
        } else {
            self.review();
        }
    }

    fn transcript(&mut self, body: &Value, seq: Option<u64>) {
        let stream = &body["stream"];
        let thread = &stream["thread"];
        if body["kind"] == "thread" && stream["id"] == self.thread && thread.is_null() {
            self.notice = "Waiting for this thread to start.".into();
            self.chat.sequence = seq;
            return;
        }
        let role = &thread["role"];
        let owned = match role["type"].as_str() {
            Some("standing") => self.standing() == self.thread,
            Some("worker") => self
                .owner(&self.thread)
                .is_some_and(|task| role["task"] == task),
            _ => false,
        };
        if body["kind"] != "thread"
            || stream["id"] != self.thread
            || thread["id"] != self.thread
            || role["bot"] != self.bot
            || !owned
            || !thread["requests"].is_array()
            || !thread["items"].is_array()
        {
            self.stop("The thread no longer matches this bot. Reconnect to refresh.");
            return;
        }
        self.chat.sequence = seq;
        self.chat.snapshot = Some(thread.clone());
        self.messages.clear();
        for item in thread["items"].as_array().unwrap() {
            let content = &item["content"];
            let harness = &content["harness"];
            let (author, text) = if let Some(text) = content["user_message"]["text"].as_str() {
                ("user", text)
            } else if harness["kind"] == "assistant_message" {
                ("assistant", harness["text"].as_str().unwrap_or_default())
            } else {
                continue;
            };
            self.messages.push(Message {
                author: author.into(),
                text: text.into(),
                streaming: false,
                item: item["id"].as_str().unwrap_or_default().into(),
            });
        }
        self.review();
    }

    fn delta(&mut self, delta: &Value) {
        self.spent += 1;
        if self.spent >= 128 {
            self.spent = 0;
            if !self.transmit(
                json!({"type":"credit","subscription":self.chat.subscription,"frames":128}),
            ) {
                return;
            }
        }
        if !self.live
            || self.chat.snapshot.is_none()
            || delta["thread"] != self.thread
            || delta["channel"] != "assistant_text"
        {
            return;
        }
        let (Some(item), Some(text)) = (delta["item"].as_str(), delta["text"].as_str()) else {
            return;
        };
        if let Some(message) = self.messages.iter_mut().find(|m| m.item == item) {
            if message.streaming && message.text.len().saturating_add(text.len()) <= 1_048_576 {
                message.text.push_str(text);
            }
        } else if text.len() <= 1_048_576
            && self.messages.iter().filter(|m| m.streaming).count() < 16
        {
            self.messages.push(Message {
                author: "assistant".into(),
                text: text.into(),
                streaming: true,
                item: item.into(),
            });
        }
    }

    fn review(&mut self) {
        self.approvals.clear();
        self.notice.clear();
        let (Some(shell), Some(thread)) = (&self.shell.snapshot, &self.chat.snapshot) else {
            return;
        };
        let requests = thread["requests"].as_array().unwrap();
        for decision in shell["decisions"].as_array().unwrap() {
            if decision["thread"] != self.thread {
                continue;
            }
            let Some(id) = decision["request"].as_str() else {
                continue;
            };
            if self.answered.contains(id) {
                continue;
            }
            let mut matches = requests.iter().filter(|r| r["id"] == id);
            let request = matches.next();
            // The shell and thread can advance independently. Neither alone authorizes an answer.
            let actionable = request.is_some_and(|r| {
                r.get("resolution") == Some(&Value::Null)
                    && r["turn"] == decision["turn"]
                    && r["details"] == decision["details"]
            }) && matches.next().is_none()
                && shell["decisions"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .filter(|d| d["request"] == id)
                    .count()
                    == 1
                && !id.is_empty()
                && decision["turn"].as_str().is_some_and(|id| !id.is_empty())
                && decision["project"]
                    .as_str()
                    .is_some_and(|id| !id.is_empty())
                && decision["project"] == thread["project"]
                && self
                    .owner(&self.thread)
                    .is_none_or(|task| decision["task"] == task);
            if actionable && let Some(approval) = approval(decision) {
                self.approvals.push(approval);
            } else {
                self.notice = "A pending request needs review in botui.".into();
            }
        }
    }
}

// Option IDs belong to each harness. Only accept the native one-use pair, including
// the wording, with no extra scope, descriptions, or session-wide options.
fn approval(decision: &Value) -> Option<Approval> {
    let d = &decision["details"];
    let summary = d["summary"].as_str()?;
    let action = match d["action"].as_str()? {
        "command" => "Command",
        "file_change" => "File change",
        "file_read" => "File read",
        "tool" => "Tool",
        _ => return None,
    };
    if d["kind"] != "approval"
        || d.as_object()?.len() != 4
        || summary.trim().is_empty()
        || d["options"] != json!([{"id":"allow","label":"Allow once"},{"id":"deny","label":"Deny"}])
    {
        return None;
    }
    Some(Approval {
        id: decision["request"].as_str()?.to_owned(),
        title: action.into(),
        detail: summary.to_owned(),
        turn: decision["turn"].as_str()?.to_owned(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc::{Receiver, Sender, channel};

    fn details() -> Value {
        json!({"kind":"approval","action":"command","summary":"cargo test",
               "options":[{"id":"allow","label":"Allow once"},{"id":"deny","label":"Deny"}]})
    }

    fn board() -> Value {
        json!({"kind":"shell", "bots":[{"id":"chief","name":"Chief","standing_thread":"home"}],
            "tasks":[{"id":"one","bot":"chief","title":"Build","threads":["worker"],
                       "phase":"working","needs_user":true},
                      {"id":"two","bot":"other","title":"Private","threads":["foreign"],
                       "phase":"working","needs_user":false}],
            "decisions":[{"request":"req","turn":"turn","thread":"worker","task":"one",
                         "project":"project","details":details()}]})
    }

    fn thread(worker: bool) -> Value {
        let id = if worker { "worker" } else { "home" };
        let role = if worker {
            json!({"type":"worker","bot":"chief","task":"one","parent":"home"})
        } else {
            json!({"type":"standing","bot":"chief"})
        };
        json!({"kind":"thread","stream":{"id":id,"thread":{
            "id":id,"role":role,"project":"project","archived":false,
            "items":[{"id":"i","content":{"user_message":{"text":"hello"}}}],
            "requests":[{"id":"req","turn":"turn","details":details(),"resolution":null}]}}})
    }

    fn snapshot(id: u64, body: Value) -> Value {
        json!({"type":"snapshot","subscription":id,"sequence":5,"body":body})
    }

    fn handshake(role: &str, paired: bool) -> (Session, Sender<Value>, Receiver<Value>) {
        let (tx, calls) = channel();
        let (frames, rx) = channel();
        let mut s = Session {
            connected: true,
            paired,
            link: Some(Link {
                tx,
                rx,
                binding: Arc::new(std::sync::OnceLock::from([1; 32])),
            }),
            ..Session::default()
        };
        frames
            .send(json!({"type":"hello","protocol":1,"role":role,"server":"nas","log_id":"0190a000-0000-7000-8000-000000000000","high_water":5}))
            .unwrap();
        assert!(s.poll());
        (s, frames, calls)
    }

    fn open_operator(paired: bool) -> (Session, Sender<Value>, Receiver<Value>) {
        let (mut s, frames, calls) = handshake("operator", paired);
        frames.send(snapshot(1, board())).unwrap();
        frames.send(snapshot(2, thread(false))).unwrap();
        assert!(s.poll());
        let body = calls.recv().unwrap()["body"].clone();
        if paired {
            assert_eq!(
                body,
                json!({"method":"subscribe_management","subscription":1})
            );
        } else {
            assert_eq!(body["target"]["kind"], "shell");
        }
        assert_eq!(calls.recv().unwrap()["body"]["target"]["thread"], "home");
        assert_eq!(calls.recv().unwrap()["type"], "credit");
        assert_eq!(s.tasks.len(), 1);
        (s, frames, calls)
    }

    fn contacts(call: u64) -> Value {
        json!({"type":"response","id":call,"body":{"kind":"contacts","entries":board()["bots"]}})
    }

    #[test]
    fn observer_only_reads_public_contacts_and_resolves_the_same_bot() {
        let (mut s, _frames, calls) = handshake("observer", true);
        assert_eq!(calls.recv().unwrap()["body"]["method"], "list_contacts");
        s.receive(contacts(1));
        let lookup = calls.recv().unwrap();
        assert_eq!(
            lookup["body"],
            json!({"method":"resolve_contact","address":"Chief@nas"})
        );
        assert!(s.tasks.is_empty() && s.thread.is_empty());
        s.receive(contacts(2));
        assert_eq!(calls.recv().unwrap()["body"]["target"]["thread"], "home");
        assert_eq!(calls.recv().unwrap()["type"], "credit");
        s.receive(snapshot(3, thread(false)));
        assert_eq!(s.messages[0].text, "hello");
        s.select_thread("worker");
        assert!(!s.send("no") && !s.decide("req", true));
        assert!(calls.try_recv().is_err());
        let (mut denied, _frames, calls) = handshake("observer", true);
        assert_eq!(calls.recv().unwrap()["body"]["method"], "list_contacts");
        denied.receive(json!({"type":"error","id":1,"code":"unknown_method"}));
        assert!(!denied.live && calls.try_recv().is_err());
    }

    #[test]
    fn paired_operator_rechecks_identity_before_writing() {
        let (mut s, _frames, calls) = open_operator(true);
        assert!(s.send("hello"));
        let lookup = calls.recv().unwrap();
        assert_eq!(lookup["body"]["method"], "resolve_contact");
        let mut changed = contacts(3);
        changed["body"]["entries"][0]["id"] = json!("different");
        s.receive(changed);
        assert!(!s.busy && !s.error.is_empty() && calls.try_recv().is_err());
        assert!(s.send("new message"));
        assert_eq!(calls.recv().unwrap()["id"], 4);
        s.receive(contacts(4));
        let sent = calls.recv().unwrap();
        assert_eq!(sent["body"]["command"]["message"]["text"], "new message");
        assert!(s.busy && calls.try_recv().is_err());
    }

    #[test]
    fn restoring_a_tab_requires_the_same_bot_task_and_thread() {
        let (mut s, _frames, _calls) = open_operator(true);
        for (task, thread, expected) in [
            ("one", "worker", "worker"),
            ("two", "worker", "home"),
            ("two", "foreign", "home"),
            ("one", "removed", "home"),
        ] {
            s.select_tab("chief", Some((task.to_owned(), thread.to_owned())));
            assert_eq!(s.thread, expected);
        }
    }

    fn closed_worker() -> Session {
        let (mut s, frames, _calls) = open_operator(true);
        s.select_thread("worker");
        s.receive(snapshot(s.chat.subscription, thread(true)));
        assert!(s.can_decide());
        frames.send(json!({"type":"offline"})).unwrap();
        s.poll();
        assert!(
            !s.connected && s.thread.is_empty() && s.messages.is_empty() && s.approvals.is_empty()
        );
        s
    }

    fn reopen(s: &mut Session, hello: Value) -> (Sender<Value>, Receiver<Value>) {
        let (tx, calls) = channel();
        let (frames, rx) = channel();
        s.link = Some(Link {
            tx,
            rx,
            binding: Arc::new(std::sync::OnceLock::from([1; 32])),
        });
        s.connected = true;
        s.paired = true;
        s.receive(hello);
        (frames, calls)
    }

    fn same_host() -> Value {
        json!({"type":"hello","protocol":1,"role":"operator","server":"nas",
            "log_id":"0190a000-0000-7000-8000-000000000000","high_water":5})
    }

    #[test]
    fn reconnect_restores_only_the_location_after_fresh_management_and_thread_snapshots() {
        let mut s = closed_worker();
        let (_frames, calls) = reopen(&mut s, same_host());
        assert_eq!(
            calls.recv().unwrap()["body"]["method"],
            "subscribe_management"
        );
        assert!(calls.try_recv().is_err() && s.thread.is_empty());
        s.receive(snapshot(1, board()));
        assert_eq!(calls.recv().unwrap()["body"]["target"]["thread"], "worker");
        assert_eq!(calls.recv().unwrap()["type"], "credit");
        assert!(s.messages.is_empty() && !s.can_decide());
        s.receive(snapshot(2, thread(true)));
        assert!(s.can_decide());
        assert!(calls.try_recv().is_err());
    }

    #[test]
    fn reconnect_does_not_expose_the_previous_location_to_a_changed_host() {
        for (field, replacement) in [
            ("server", json!("different")),
            ("role", json!("observer")),
            ("log_id", json!("0190a000-0000-7000-8000-000000000099")),
            ("high_water", json!(4)),
            ("high_water", Value::Null),
        ] {
            let mut s = closed_worker();
            let mut hello = same_host();
            hello[field] = replacement;
            let (_frames, calls) = reopen(&mut s, hello);
            assert!(!s.connected && calls.try_recv().is_err(), "{field}");
        }
    }

    #[test]
    fn reconnect_rejects_replaced_credentials_and_explicit_disconnect_forgets_the_thread() {
        let mut s = closed_worker();
        s.resume.as_mut().unwrap().binding = [2; 32];
        let (_frames, calls) = reopen(&mut s, same_host());
        assert!(!s.connected && calls.try_recv().is_err());
        s.disconnect();
        assert!(s.resume.is_none());
        let (_frames, calls) = reopen(&mut s, same_host());
        s.receive(snapshot(1, board()));
        assert!(s.connected);
        assert_eq!(
            calls.recv().unwrap()["body"]["method"],
            "subscribe_management"
        );
        assert_eq!(calls.recv().unwrap()["body"]["target"]["thread"], "home");
    }

    #[test]
    fn reconnect_rejects_a_rollback_past_the_most_recent_live_event() {
        let (mut s, _frames, _calls) = open_operator(true);
        s.receive(
            json!({"type":"event","subscription":1,"sequence":6,"previous":5,
            "body":{"kind":"shell","changes":[]}}),
        );
        s.receive(json!({"type":"offline"}));
        let (_frames, calls) = reopen(&mut s, same_host());
        assert!(!s.connected && calls.try_recv().is_err());
    }

    #[test]
    fn reconnect_refuses_changed_task_bot_and_thread_ownership() {
        for field in ["id", "bot", "threads"] {
            let mut s = closed_worker();
            let (_frames, calls) = reopen(&mut s, same_host());
            let mut different = board();
            different["tasks"][0][field] = if field == "threads" {
                json!(["different"])
            } else {
                json!("different")
            };
            s.receive(snapshot(1, different));
            assert_eq!(
                calls.recv().unwrap()["body"]["method"],
                "subscribe_management"
            );
            assert!(
                !s.connected && s.bot.is_empty() && calls.try_recv().is_err(),
                "{field}"
            );
        }
    }

    #[test]
    fn late_frames_cannot_replace_a_worker() {
        let (mut s, _frames, calls) = open_operator(false);
        s.select_thread("foreign");
        assert!(calls.try_recv().is_err());
        s.select_thread("worker");
        s.receive(snapshot(2, thread(false)));
        assert!(s.messages.is_empty());
        s.receive(snapshot(s.chat.subscription, thread(true)));
        assert_eq!(s.messages[0].text, "hello");
        assert!(!s.send("no"));
        assert_eq!(calls.try_iter().count(), 3); // unsubscribe, subscribe, credit
    }

    #[test]
    fn sends_one_command_and_reports_uncertainty_after_a_drop() {
        let (mut s, frames, calls) = open_operator(false);
        assert!(s.send("run tests"));
        assert!(!s.send("again"));
        let frame = calls.recv().unwrap();
        assert_eq!(frame["body"]["thread"], "home");
        assert_eq!(frame["body"]["command"]["message"]["text"], "run tests");
        assert_eq!(
            Uuid::parse_str(frame["body"]["command_id"].as_str().unwrap())
                .unwrap()
                .get_version_num(),
            7
        );
        frames.send(json!({"type":"offline"})).unwrap();
        s.poll();
        assert!(!s.connected && !s.can_send() && s.messages.is_empty());
        assert!(s.error.contains("unknown"));
        assert!(calls.try_recv().is_err());
    }

    #[test]
    fn answers_only_current_matching_requests_and_never_twice() {
        for allow in [false, true] {
            let (mut s, _frames, calls) = open_operator(false);
            assert!(s.approvals.is_empty());
            s.select_thread("worker");
            s.receive(snapshot(s.chat.subscription, thread(true)));
            assert!(s.can_decide() && !s.can_send());
            assert!(!s.decide("wrong", allow));
            assert!(s.decide("req", allow));
            let last = calls.try_iter().last().unwrap();
            assert_eq!(
                last["body"]["command"],
                json!({"type":"answer_request","request":"req",
                "answer":{"kind":"choose","option":if allow {"allow"} else {"deny"}}})
            );
            s.receive(json!({"type":"response","id":last["id"],"body":{"kind":"outcome","result":"accepted"}}));
            s.review();
            assert!(!s.busy && !s.decide("req", allow));
            assert!(calls.try_recv().is_err());
        }
    }

    #[test]
    fn changed_scope_resolved_requests_and_queued_withdrawals_block_approval() {
        let (mut s, frames, calls) = open_operator(false);
        let mut scope = board()["decisions"][0].clone();
        scope["details"]["options"][0]["label"] = json!("Allow always");
        assert!(approval(&scope).is_none());
        for path in [
            "/requests/0/resolution",
            "/requests/0/turn",
            "/project",
            "/requests/0/details/summary",
        ] {
            s.select_thread("worker");
            let mut chat = thread(true);
            *chat["stream"]["thread"].pointer_mut(path).unwrap() = json!("changed");
            s.receive(snapshot(s.chat.subscription, chat));
            assert!(!s.can_decide());
        }
        s.select_thread("worker");
        s.receive(snapshot(s.chat.subscription, thread(true)));
        assert!(s.can_decide());
        frames
            .send(
                json!({"type":"event","subscription":1,"previous":5,"sequence":8,
            "body":{"kind":"shell","changes":[{"kind":"decision_closed","request":"req"}]}}),
            )
            .unwrap();
        assert!(!s.decide("req", true));
        assert!(
            calls
                .try_iter()
                .all(|f| f["body"]["method"] != "thread_command")
        );
    }

    #[test]
    fn streaming_replenishes_credit_and_gaps_require_fresh_snapshots() {
        let (mut s, _frames, calls) = open_operator(false);
        for _ in 0..128 {
            s.receive(json!({"type":"delta","subscription":2,"delta":{
                "thread":"home","item":"new","text":"a","channel":"assistant_text"}}));
        }
        assert!(s.messages[1].streaming);
        assert_eq!(s.messages[1].text.len(), 128);
        assert_eq!(calls.recv().unwrap()["frames"], 128);
        s.receive(json!({"type":"event","subscription":1,"previous":1,"sequence":7}));
        assert!(!s.live && !s.can_send() && s.messages.is_empty());
        let subscribe = calls.try_iter().last().unwrap();
        assert_eq!(subscribe["id"], subscribe["body"]["subscription"]);
        s.receive(snapshot(s.shell.subscription, board()));
        assert!(!s.can_send());
        s.receive(snapshot(s.chat.subscription, thread(false)));
        assert!(s.can_send());
        s.receive(json!({"type":"resync","subscription":s.chat.subscription}));
        assert!(!s.can_send() && s.messages.is_empty());
    }

    #[test]
    fn native_controls_require_separate_confirmation_for_the_same_turn() {
        use rune::{Env, Runtime};
        fn click(rt: &mut Runtime<crate::State>, name: &str) {
            let (x, y) = rt.find(name).unwrap_or_else(|| panic!("missing {name}"));
            rt.pointer_down(x, y);
            rt.pointer_up(x, y);
            for _ in 0..30 {
                rt.frame(1. / 60.);
            }
        }
        for allow in [true, false] {
            let (mut session, _frames, calls) = open_operator(false);
            session.select_thread("worker");
            session.receive(snapshot(session.chat.subscription, thread(true)));
            let _ = calls.try_iter().count();
            let state = crate::State {
                workspace: true,
                session,
                ..Default::default()
            };
            let mut rt = Runtime::new(state, crate::view::root, (970., 620.), Env::new(false, 1.));
            rt.frame(0.);
            let action = format!("decision-{allow}-req");
            click(&mut rt, &action);
            assert!(rt.state.confirmation.is_some() && calls.try_recv().is_err());
            click(&mut rt, "cancel");
            assert!(rt.state.confirmation.is_none() && calls.try_recv().is_err());
            click(&mut rt, &action);
            click(&mut rt, "confirm");
            let sent = calls.try_recv().unwrap();
            assert_eq!(
                sent["body"]["command"]["answer"]["option"],
                if allow { "allow" } else { "deny" }
            );
            assert!(calls.try_recv().is_err());
        }
        let (mut session, _frames, calls) = open_operator(false);
        session.select_thread("worker");
        session.receive(snapshot(session.chat.subscription, thread(true)));
        let _ = calls.try_iter().count();
        let original = session.approvals[0].clone();
        session.approvals[0].turn = "another".into();
        let mut state = crate::State {
            workspace: true,
            confirmation: Some(("worker".into(), original, true)),
            session,
            ..Default::default()
        };
        state.confirm();
        assert!(state.confirmation.is_none() && calls.try_recv().is_err());
    }
}
