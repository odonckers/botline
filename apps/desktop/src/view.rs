use super::{Mode, Pairing, State};
use crate::session::{Bot, Message, Task};
use rune::{
    Color, Cx, El, Key, KeyEvent, ScrollSpec, TextEdit, TextStyle, col, el, row, text, text_input,
};

// Native window controls remain owned by the platform.
#[derive(Clone, Copy)]
struct Palette {
    chrome: u32,
    rail: u32,
    paper: u32,
    soft: u32,
    line: u32,
    ink: u32,
    sub: u32,
    accent: u32,
    alert: u32,
    warn_bg: u32,
}
const DAY: Palette = Palette {
    chrome: 0xf4f3f7,
    rail: 0xe9e8ed,
    paper: 0xffffff,
    soft: 0xf5f5f7,
    line: 0xe0dfe4,
    ink: 0x232327,
    sub: 0x66666e,
    accent: 0x365ccd,
    alert: 0x944021,
    warn_bg: 0xfff4df,
};
const NIGHT: Palette = Palette {
    chrome: 0x1c1c20,
    rail: 0x141417,
    paper: 0x26262a,
    soft: 0x323238,
    line: 0x414148,
    ink: 0xf4f4f6,
    sub: 0xb4b4bd,
    accent: 0xa4bdff,
    alert: 0xffc387,
    warn_bg: 0x453628,
};
fn c(hex: u32) -> Color {
    Color::srgb(hex)
}
fn label(s: impl AsRef<str>, size: f32, weight: f32, ink: u32) -> El {
    text(s.as_ref().to_owned())
        .font(TextStyle::new(size, weight))
        .color(c(ink))
}
fn terminal(s: impl AsRef<str>, ink: u32) -> El {
    text(s.as_ref().to_owned())
        .font(TextStyle::new(14., 410.).mono())
        .color(c(ink))
}
fn dot(ink: u32) -> El {
    el().size(7., 7.).radius(4.).fill(c(ink))
}
fn spacer() -> El {
    el().grow(1.)
}
fn rule(t: Palette) -> El {
    el().w_full().h(1.).fill(c(t.line))
}
fn button(t: Palette, key: &'static str, title: &str, primary: bool, action: fn(&mut State)) -> El {
    row()
        .key(key)
        .role("button")
        .label(title.to_owned())
        .focusable(true)
        .h(31.)
        .center()
        .px(12.)
        .radius(8.)
        .fill(c(if primary { t.ink } else { t.soft }))
        .hover_fill(c(if primary { t.accent } else { t.line }))
        .on_press(action)
        .child(label(
            title,
            13.,
            570.,
            if primary { t.paper } else { t.ink },
        ))
}

fn badge(name: &str) -> El {
    let i = name.bytes().fold(0usize, |n, b| n.wrapping_add(b as usize)) % 6;
    let bg = [0x4579df, 0x2b9985, 0x9061ce, 0xd87141, 0x765eb6, 0x4071c8][i];
    let mut icon = row().center_y().gap(1.6);
    for height in [
        [5., 11., 8.],
        [9., 5., 11.],
        [7., 11., 7.],
        [11., 7., 5.],
        [5., 9., 11.],
        [10., 5., 10.],
    ][i]
    {
        icon = icon.child(el().size(2.2, height).radius(1.1).fill(c(0xffffff)));
    }
    el().size(20., 19.)
        .radius(5.5)
        .fill(c(bg))
        .border(1., Color::srgba(0x00000012))
        .center()
        .shadow(1., 1., Color::srgba(0x0000001a))
        .child(icon)
}
fn toggle(
    t: Palette,
    key: &'static str,
    title: &str,
    right: bool,
    active: bool,
    f: fn(&mut State),
) -> El {
    let ink = if active { t.ink } else { t.sub };
    let mut glyph = row().size(16., 13.).radius(3.).border(1.3, c(ink));
    let side = el()
        .size(4., 10.)
        .radius(1.5)
        .fill(c(if active { ink } else { t.line }));
    glyph = if right {
        glyph.child(spacer()).child(side)
    } else {
        glyph.child(side).child(spacer())
    };
    el().size(29., 28.)
        .center()
        .radius(7.)
        .key(key)
        .role("button")
        .label(title)
        .help(title)
        .focusable(true)
        .hover_fill(c(t.rail))
        .child(glyph)
        .on_press(f)
}
// Rune wraps at word boundaries. Keep the full destination and port visible
// even for long unbroken DNS names.
fn review_address(address: &str) -> String {
    let mut display = String::new();
    for (index, ch) in address.chars().enumerate() {
        if index > 0 && index % 40 == 0 {
            display.push('\n');
        }
        display.push(ch);
    }
    display
}

fn onboarding(s: &State, t: Palette) -> El {
    let mut modes = row()
        .w_full()
        .h(34.)
        .padding(3.)
        .gap(3.)
        .radius(10.)
        .fill(c(t.rail));
    for (mode, title, key) in [
        (Mode::Local, "Local socket", "local"),
        (Mode::Saved, "Saved host", "saved"),
        (Mode::Pair, "Pair device", "pair"),
        (Mode::File, "File", "remote"),
    ] {
        if mode == Mode::Local && cfg!(windows) {
            continue;
        }
        let selected = s.mode == mode;
        let mut tab = row()
            .grow(1.)
            .h_full()
            .center()
            .radius(8.)
            .key(key)
            .role("button")
            .label(title)
            .focusable(true)
            .child(label(
                title,
                13.,
                560.,
                if selected { t.ink } else { t.sub },
            ));
        if selected {
            tab = tab
                .fill(c(t.paper))
                .shadow(1., 3., Color::srgba(0x11112024));
        }
        modes = modes.child(tab.on_press(move |s: &mut State| {
            if s.mode != mode {
                s.select(mode);
            }
        }));
    }
    let (title, hint, help) = match s.mode {
        Mode::Pair => (
            "One-time invitation",
            "Paste a botd-pair:// link",
            "Use a private invitation from a trusted host. Check the destination before pairing. Botline saves this device in your system credential store.",
        ),
        Mode::Saved => (
            "Server address",
            "nas.example:7443",
            "Enter the address and port used for pairing. Operators load the host’s full inventory. Observers see public contacts only.",
        ),
        Mode::File => (
            "Credentials file and destination",
            "/path/to/credentials.toml#name@host:port",
            "Use an existing botd credentials file. Operators load the host’s full inventory. Observers see public contacts only.",
        ),
        Mode::Local => (
            "Unix socket path",
            "/absolute/path/to/server.sock",
            "Use a running botd instance and a private socket owned by your account. An operator connection loads the host’s full inventory.",
        ),
    };
    let mut content = col()
        .key(match s.pairing {
            Pairing::Idle => "connect-form",
            Pairing::Review(_) => "pair-review",
            Pairing::Pending(_) => "pair-progress",
        })
        .w(428.)
        .gap(14.)
        .child(
            row()
                .center_y()
                .gap(8.)
                .child(badge("Botline"))
                .child(label("Botline", 15., 650., t.ink)),
        )
        .child(el().h(6.))
        .child(label(
            match s.pairing {
                Pairing::Review(_) => "Review invitation",
                Pairing::Pending(_) => "Pairing device…",
                Pairing::Idle => "Connect to a host",
            },
            25.,
            650.,
            t.ink,
        ));
    match &s.pairing {
        Pairing::Pending(_) => {
            content = content.child(
                label(
                    "Keep this window open. Your system may ask to unlock its credential store.",
                    13.,
                    410.,
                    t.sub,
                )
                .w_full()
                .wrap(),
            );
        }
        Pairing::Review(invite) => {
            let pin = &invite.fingerprint;
            let help = "Confirm these details with the host owner. This uses the invitation once and saves a device credential. You can connect after pairing.";
            content = content
                .child(label("Server address", 13., 550., t.sub))
                .child(
                    terminal(review_address(&invite.address), t.ink)
                        .w_full()
                        .wrap(),
                )
                .child(label("Certificate fingerprint · SHA-256", 13., 550., t.sub))
                .child(
                    terminal(format!("{}\n{}", &pin[..32], &pin[32..]), t.ink)
                        .w_full()
                        .wrap(),
                )
                .child(label(help, 13., 410., t.sub).w_full().wrap())
                .child(
                    row()
                        .w_full()
                        .gap(8.)
                        .child(button(t, "cancel-pair", "Cancel", false, |s| {
                            s.select(Mode::Pair)
                        }))
                        .child(spacer())
                        .child(button(
                            t,
                            "confirm-pair",
                            "Pair and save",
                            true,
                            State::pair,
                        )),
                );
        }
        Pairing::Idle => {
            content = content
                .child(modes)
                .child(label(title, 13., 550., t.ink))
                .child(
                    text_input(&s.route, TextStyle::new(13., 400.).mono())
                        .key(if s.mode == Mode::Pair {
                            "invitation"
                        } else {
                            "route"
                        })
                        .single_line()
                        .label(title)
                        .placeholder(hint, c(t.sub))
                        .color(c(t.ink))
                        .w_full()
                        .h(39.)
                        .px(11.)
                        .py(10.)
                        .radius(8.)
                        .fill(c(t.paper))
                        .border(1., c(t.line))
                        .on_edit(|s: &mut State| {
                            s.notice.clear();
                            &mut s.route
                        })
                        .on_submit(|s: &mut State, _| s.connect()),
                )
                .child(label(help, 13., 410., t.sub).w_full().wrap());
            if !s.notice.is_empty() {
                content = content.child(
                    label(&s.notice, 13., 550., t.accent)
                        .key("paired-notice")
                        .w_full()
                        .wrap(),
                );
            }
            if !s.session.error.is_empty() {
                content = content.child(
                    label(&s.session.error, 13., 500., t.alert)
                        .key("form-error")
                        .w_full()
                        .wrap(),
                );
            }
            content = content.child(
                row()
                    .w_full()
                    .gap(8.)
                    .child(button(t, "example", "Explore offline", false, sample))
                    .child(spacer())
                    .child(button(
                        t,
                        "connect",
                        if s.mode == Mode::Pair {
                            "Review"
                        } else {
                            "Connect"
                        },
                        true,
                        State::connect,
                    )),
            );
        }
    }
    col().w_full().h_full().fill(c(t.chrome)).padding(8.).child(
        col()
            .w_full()
            .h_full()
            .center()
            .radius(12.)
            .fill(c(t.paper))
            .border(1., c(t.line))
            .child(content),
    )
}
fn select(s: &mut State, id: &str) {
    if s.session.bot == id || s.session.busy {
        return;
    }
    let key = (s.session.bot.clone(), s.session.thread.clone());
    if !s.draft.text.is_empty() {
        s.drafts
            .insert(key, std::mem::replace(&mut s.draft, TextEdit::new("")));
    }
    s.clear_input();
    // Remember a location only. Recheck its owner against the current inventory
    // before subscribing again. Never restore a transcript or approval from a tab.
    if let Some(task) = s
        .session
        .tasks
        .iter()
        .find(|t| t.threads.contains(&s.session.thread))
    {
        s.workers.insert(
            s.session.bot.clone(),
            (task.id.clone(), s.session.thread.clone()),
        );
    }
    let previous = s.workers.remove(id);
    if s.sample {
        example_bot(s, id);
        if let Some((_, thread)) = previous {
            example_thread(s, &thread);
        }
    } else {
        s.session.select_tab(id, previous);
    }
    if let Some(saved) = s
        .drafts
        .remove(&(s.session.bot.clone(), s.session.thread.clone()))
    {
        s.draft = saved;
    }
}

pub fn shortcut(s: &mut State, e: &KeyEvent) -> bool {
    if !s.workspace || e.mods.alt {
        return false;
    }
    if e.key == Key::Tab && e.mods.ctrl && !e.mods.logo {
        let bots = &s.session.bots;
        let Some(index) = bots.iter().position(|b| b.id == s.session.bot) else {
            return false;
        };
        let step = if e.mods.shift { bots.len() - 1 } else { 1 };
        let next = bots[(index + step) % bots.len()].id.clone();
        select(s, &next);
        return true;
    }
    if !e.mods.cmd || e.mods.shift {
        return false;
    }
    match e.key {
        Key::Command('b') if s.session.bots.len() <= 5 => s.sidebar = !s.sidebar,
        Key::Command('j') => s.tasks_open = !s.tasks_open,
        Key::Command(digit @ '1'..='9') => {
            let index = (digit as u8 - b'1') as usize;
            let Some(bot) = s.session.bots.get(index) else {
                return false;
            };
            select(s, &bot.id.clone());
        }
        _ => return false,
    }
    true
}

fn tabs(s: &State, t: Palette, side: bool) -> El {
    let mut list = if side {
        col()
            .w_full()
            .grow(1.)
            .shrink()
            .min_h(0.)
            .gap(3.)
            .scroll(ScrollSpec {
                stick_bottom: false,
            })
    } else {
        row()
            .grow(1.)
            .shrink()
            .min_w(0.)
            .h(34.)
            .center_y()
            .padding(3.)
            .gap(2.)
            .radius(13.)
            .fill(c(t.rail))
    };
    for (i, b) in s.session.bots.iter().enumerate() {
        let id = b.id.clone();
        let active = s.session.bot == b.id;
        let mut tab = row()
            .key(format!("bot-{id}"))
            .role("button")
            .label(b.name.clone())
            .help(b.name.clone())
            .focusable(true)
            .center_y()
            .gap(8.)
            .px(9.)
            .radius(if side { 12. } else { 10. });
        if side {
            tab = tab.h(38.).w_full();
        } else {
            tab = tab.h_full().grow(1.).shrink().min_w(0.).w(0.);
        }
        if active {
            tab = tab
                .fill(c(t.paper))
                .border(1., Color::srgba(0x78788028))
                .shadow(1., 3., Color::srgba(0x12122522));
        } else {
            tab = tab.hover_fill(c(t.soft));
        }
        tab = tab
            .child(badge(&b.name))
            .child(
                label(
                    &b.name,
                    13.,
                    if active { 600. } else { 470. },
                    if active { t.ink } else { t.sub },
                )
                .shrink()
                .max_lines(1),
            )
            .child(spacer());
        if side && i < 9 {
            tab = tab.child(label(format!("{}", i + 1), 11., 460., t.sub));
        }
        list = list.child(tab.on_press(move |s: &mut State| select(s, &id)));
    }
    list
}
fn identity(s: &State, t: Palette) -> El {
    row()
        .w(120.)
        .center_y()
        .gap(8.)
        .child(dot(if s.session.live { 0x36a475 } else { 0xd19033 }))
        .child(
            col()
                .shrink()
                .min_w(0.)
                .gap(1.)
                .child(
                    label(
                        if s.session.server.is_empty() {
                            "Botline"
                        } else {
                            &s.session.server
                        },
                        13.,
                        660.,
                        t.ink,
                    )
                    .max_lines(1),
                )
                .child(
                    label(
                        if s.sample {
                            "Offline example"
                        } else if s.session.live {
                            &s.session.role
                        } else {
                            &s.session.status
                        },
                        11.,
                        450.,
                        t.sub,
                    )
                    .max_lines(1),
                ),
        )
}
pub fn root(s: &State, cx: &mut Cx<State>) -> El {
    let t = if cx.system_dark() { NIGHT } else { DAY };
    if !s.workspace {
        return onboarding(s, t).key("connection-screen");
    }
    let side = s.sidebar || s.session.bots.len() > 5;
    let mut bar = row()
        .w_full()
        .h(46.)
        .px(7.)
        .center_y()
        .gap(10.)
        .child(if s.session.bots.len() > 5 {
            badge("Botline")
        } else {
            toggle(t, "sidebar", "Vertical tabs", false, side, |s| {
                s.sidebar = !s.sidebar
            })
        })
        .child(identity(s, t));
    if !side && !s.session.bots.is_empty() {
        bar = bar
            .child(el().w(12.).key("tab-gap"))
            .child(tabs(s, t, false).key("tab-strip"));
    } else {
        bar = bar.child(spacer().key("tab-spacer"));
    }
    bar = bar
        .child(toggle(t, "tasks", "Task pane", true, s.tasks_open, |s| {
            s.tasks_open = !s.tasks_open
        }))
        .child(button(
            t,
            "leave",
            if s.sample {
                "Exit example"
            } else if !s.session.connected {
                "Change host"
            } else {
                "Disconnect"
            },
            false,
            State::leave,
        ));
    let mut panes = row().w_full().grow(1.).shrink().min_h(0.).gap(7.);
    if side {
        panes = panes.child(
            col()
                .key("rail")
                .w(207.)
                .h_full()
                .px(3.)
                .py(10.)
                .gap(10.)
                .child(row().px(10.).child(label("Bots", 12., 570., t.sub)))
                .child(tabs(s, t, true)),
        );
    }
    panes = panes.child(conversation(s, t).key("conversation"));
    if s.tasks_open {
        panes = panes.child(tasks(s, t).key("task-list"));
    }
    col()
        .w_full()
        .h_full()
        .fill(c(t.chrome))
        .px(8.)
        .pb(8.)
        .key("workspace")
        .child(bar.key("toolbar"))
        .child(panes.key("panes"))
}

fn change_thread(s: &mut State, id: &str) {
    if s.session.busy || s.session.thread == id {
        return;
    }
    let key = (s.session.bot.clone(), s.session.thread.clone());
    if !s.draft.text.is_empty() {
        s.drafts
            .insert(key, std::mem::replace(&mut s.draft, TextEdit::new("")));
    }
    s.clear_input();
    if s.sample {
        example_thread(s, id)
    } else {
        s.session.select_thread(id);
    }
    if let Some(saved) = s
        .drafts
        .remove(&(s.session.bot.clone(), s.session.thread.clone()))
    {
        s.draft = saved;
    }
}
fn pane(t: Palette) -> El {
    col()
        .h_full()
        .radius(11.)
        .fill(c(t.paper))
        .border(1., c(t.line))
}
fn tasks(s: &State, t: Palette) -> El {
    let mut list = col()
        .w_full()
        .grow(1.)
        .shrink()
        .min_h(0.)
        .gap(4.)
        .px(6.)
        .pb(10.)
        .scroll(ScrollSpec {
            stick_bottom: false,
        });
    if s.session.tasks.is_empty() {
        list = list.child(label("No tasks for this bot", 13., 450., t.sub).padding(10.));
    }
    for task in &s.session.tasks {
        let selected = task.threads.contains(&s.session.thread);
        let phase = task.phase.to_lowercase();
        let indicator = match phase.as_str() {
            _ if task.needs_user => 0xdc872e,
            "working" | "running" => 0x26a469,
            "done" | "completed" | "finished" => 0x8691a2,
            _ => 0x9972d5,
        };
        let mut card = col()
            .key(format!("task-{}", task.id))
            .w_full()
            .padding(10.)
            .gap(7.)
            .radius(9.)
            .fill(c(if selected { t.soft } else { t.paper }))
            .child(
                row()
                    .w_full()
                    .center_y()
                    .gap(8.)
                    .child(dot(indicator))
                    .child(label(&task.title, 13., 580., t.ink).shrink().wrap()),
            )
            .child(
                label(
                    if task.needs_user {
                        "Review needed"
                    } else {
                        &task.phase
                    },
                    12.,
                    440.,
                    if task.needs_user { t.alert } else { t.sub },
                )
                .pl(15.),
            );
        if !task.doing.is_empty() {
            card = card.child(label(&task.doing, 12., 420., t.sub).w_full().pl(15.).wrap());
        }
        for (i, id) in task.threads.iter().enumerate() {
            let thread = id.clone();
            let active = &s.session.thread == id;
            let title = if active {
                "Viewing thread".into()
            } else {
                format!("Thread {}  →", i + 1)
            };
            card = card.child(
                row().w_full().pl(15.).child(
                    row()
                        .key(format!("worker-{id}"))
                        .role("button")
                        .label(title.clone())
                        .focusable(true)
                        .px(10.)
                        .h(24.)
                        .center_y()
                        .radius(10.)
                        .fill(c(if active { t.paper } else { t.soft }))
                        .hover_fill(c(t.rail))
                        .child(label(
                            title,
                            12.,
                            500.,
                            if active { t.accent } else { t.sub },
                        ))
                        .on_press(move |s: &mut State| change_thread(s, &thread)),
                ),
            );
        }
        list = list.child(card);
    }
    pane(t)
        .w(261.)
        .child(
            row()
                .h(39.)
                .px(13.)
                .gap(8.)
                .center_y()
                .child(label("Tasks", 13., 630., t.ink))
                .child(label(s.session.tasks.len().to_string(), 12., 500., t.sub)),
        )
        .child(list)
}

fn conversation(s: &State, t: Palette) -> El {
    let session = &s.session;
    let bot = session.bots.iter().find(|b| b.id == session.bot);
    let name = bot.map_or("Botline", |b| b.name.as_str());
    let worker = session
        .tasks
        .iter()
        .find(|job| job.threads.contains(&session.thread));
    let mut header = row()
        .w_full()
        .center_y()
        .gap(7.)
        .h(40.)
        .px(13.)
        .child(badge(name))
        .child(label(name, 13., 640., t.ink).max_lines(1).shrink())
        .child(
            label(
                worker.map_or("Conversation", |job| &job.title),
                13.,
                450.,
                t.sub,
            )
            .max_lines(1)
            .shrink(),
        )
        .child(spacer());
    if let (Some(_), Some(b)) = (worker, bot) {
        let id = b.standing.clone();
        header = header.child(
            row()
                .key("home")
                .role("button")
                .label("Conversation")
                .focusable(true)
                .center()
                .h(27.)
                .px(7.)
                .radius(6.)
                .hover_fill(c(t.soft))
                .child(label("Back to chat", 12., 560., t.accent))
                .on_press(move |s: &mut State| change_thread(s, &id)),
        );
    }
    let mut panel = pane(t)
        .grow(1.)
        .shrink()
        .min_w(0.)
        .child(header.key("chat-header"));
    if !session.error.is_empty() {
        panel = panel.child(
            col()
                .key("error")
                .w_full()
                .fill(c(t.warn_bg))
                .padding(12.)
                .child(label(&session.error, 14., 500., t.alert).w_full().wrap()),
        );
    }
    if !session.connected && !s.sample {
        return panel.child(
            col()
                .w_full()
                .grow(1.)
                .center()
                .gap(15.)
                .child(label("Connection closed", 20., 650., t.ink))
                .child(button(t, "reconnect", "Reconnect", true, State::connect)),
        );
    }
    let mut history = col()
        .key(format!("log-{}", session.thread))
        .grow(1.)
        .w_full()
        .shrink()
        .min_h(0.)
        .px(10.)
        .py(11.)
        .gap(18.)
        .scroll(ScrollSpec::stick_bottom());
    if session.messages.is_empty() {
        history = history.child(terminal(
            if !session.live {
                &session.status
            } else if bot.is_none() {
                "No bots available"
            } else {
                "No messages yet"
            },
            t.sub,
        ));
    }
    for m in &session.messages {
        let mine = m.author == "user" || m.author == "You";
        let mark = if mine {
            terminal("›", t.sub)
        } else {
            el().w(9.)
                .pt(6.)
                .child(dot(if m.streaming { 0x26a469 } else { t.ink }))
        };
        let mut line = row()
            .key(format!("item-{}", m.item))
            .w_full()
            .gap(8.)
            .px(6.)
            .py(5.)
            .child(mark)
            .child(terminal(&m.text, t.ink).grow(1.).shrink().min_w(0.).wrap());
        if mine {
            line = line.fill(c(t.soft)).radius(5.);
        }
        history = history.child(line);
        if m.streaming {
            history = history.child(terminal("Responding…", t.sub).pl(22.));
        }
    }
    if !session.notice.is_empty() {
        history = history.child(label(&session.notice, 13., 450., t.sub).w_full().wrap());
    }
    for a in &session.approvals {
        let id = a.id.clone();
        let mut card = col()
            .key(format!("approval-{id}"))
            .padding(15.)
            .w_full()
            .gap(10.)
            .radius(10.)
            .fill(c(t.warn_bg))
            .child(label(&a.title, 15., 660., t.alert).w_full().wrap())
            .child(label(&a.detail, 14., 460., t.ink).w_full().wrap());
        if !s.sample && session.can_decide() {
            let mut actions = row().gap(9.);
            if let Some((_, pending, allow)) = &s.confirmation
                && pending == a
            {
                actions = actions
                    .child(button(
                        t,
                        "confirm",
                        if *allow {
                            "Confirm allow once"
                        } else {
                            "Confirm denial"
                        },
                        true,
                        State::confirm,
                    ))
                    .child(button(t, "cancel", "Cancel", false, |s| {
                        s.confirmation = None
                    }));
            } else {
                for (allow, title) in [(false, "Deny"), (true, "Allow once")] {
                    let selected = (session.thread.clone(), a.clone(), allow);
                    actions = actions.child(
                        el().key(format!("decision-{allow}-{id}"))
                            .role("button")
                            .label(title)
                            .focusable(true)
                            .h(36.)
                            .center()
                            .px(13.)
                            .radius(8.)
                            .fill(c(if allow { t.ink } else { t.paper }))
                            .child(label(
                                title,
                                13.,
                                620.,
                                if allow { t.paper } else { t.alert },
                            ))
                            .on_press(move |s: &mut State| s.confirmation = Some(selected.clone())),
                    );
                }
            }
            card = card.child(actions);
        }
        history = history.child(card);
    }
    panel = panel.child(history);

    let mut bottom = col()
        .key(if session.can_send() && !s.sample {
            "compose"
        } else {
            "read-only"
        })
        .w_full()
        .px(15.)
        .pb(13.)
        .pt(8.)
        .gap(9.);
    if !s.sample && session.can_send() {
        bottom = bottom
            .child(rule(t))
            .child(
                row()
                    .w_full()
                    .gap(7.)
                    .center_y()
                    .child(terminal("❯", t.ink))
                    .child(
                        text_input(&s.draft, TextStyle::new(14., 400.).mono())
                            .key("message")
                            .label("Message")
                            .placeholder("Message this bot…", c(t.sub))
                            .color(c(t.ink))
                            .h(31.)
                            .py(6.)
                            .grow(1.)
                            .shrink()
                            .min_w(0.)
                            .on_edit(|s: &mut State| &mut s.draft)
                            .on_submit(|s: &mut State, _| s.submit()),
                    )
                    .child(button(t, "send", "Send", true, State::submit)),
            )
            .child(rule(t));
    } else {
        bottom = bottom.child(rule(t)).child(
            label(
                if s.sample {
                    "Offline example · Connect to a host to send messages."
                } else if session.busy {
                    "Waiting for botd…"
                } else if worker.is_some() {
                    "Worker thread · Read only"
                } else if session.role == "observer" {
                    "Observer · Read only"
                } else {
                    "Messages unavailable"
                },
                12.,
                450.,
                t.sub,
            )
            .w_full()
            .wrap(),
        );
    }
    panel.child(bottom)
}

// An offline, read-only walkthrough. It never attaches a transport.
pub fn sample(s: &mut State) {
    s.leave();
    s.sample = true;
    s.workspace = true;
    s.session.status = "Offline preview".into();
    s.session.bots = ["Clover", "Atlas", "Fern"]
        .into_iter()
        .map(|name| Bot {
            id: name.into(),
            name: name.into(),
            standing: format!("{name}-home"),
        })
        .collect();
    example_bot(s, "Clover");
}
fn example_bot(s: &mut State, name: &str) {
    s.session.bot = name.into();
    let tasks = match name {
        "Clover" => vec![
            (
                "Check archive recovery",
                "Working",
                "Comparing restored files with their original checksums.",
            ),
            ("Review the retention policy", "Queued", ""),
            ("Index project notes", "Completed", ""),
        ],
        "Atlas" => vec![("Test duplicate delivery", "Completed", "")],
        _ => vec![(
            "Prepare the handover",
            "Working",
            "Collecting test results.",
        )],
    };
    s.session.tasks = tasks
        .into_iter()
        .enumerate()
        .map(|(i, (title, phase, doing))| Task {
            id: format!("{name}-{i}"),
            bot: name.into(),
            title: title.into(),
            phase: phase.into(),
            doing: doing.into(),
            threads: if phase == "Queued" {
                vec![]
            } else {
                vec![format!("{name}-worker-{i}")]
            },
            needs_user: false,
        })
        .collect();
    example_thread(s, &format!("{name}-home"));
}
fn example_thread(s: &mut State, id: &str) {
    s.session.thread = id.into();
    let bot = s.session.bot.as_str();
    let lines = match id {
        "Clover-home" => vec![
            ("You", "Did last night’s backup finish?"),
            (
                bot,
                "Yes. The NAS saved 842 photos at 3:12 AM. I checked the file count and found no missing entries.",
            ),
            (
                "You",
                "Can we restore a small sample before we change the retention policy?",
            ),
            (
                bot,
                "I’m restoring 12 photos to a temporary folder and comparing their checksums. The original files will stay in place. You can follow the check in the archive recovery thread.",
            ),
        ],
        "Clover-worker-0" => vec![
            ("You", "Restore a sample of 12 photos."),
            (
                bot,
                "All 12 photos restored. I’m comparing the checksums now.",
            ),
        ],
        "Clover-worker-2" => vec![(bot, "Indexed 23 documents in the archive project.")],
        "Atlas-home" | "Atlas-worker-0" => vec![(
            bot,
            "Both deliveries returned the same receipt. Only one task was created.",
        )],
        _ => vec![(
            bot,
            "I’m preparing a summary of the recovery checks for the next shift.",
        )],
    };
    s.session.messages = lines
        .into_iter()
        .enumerate()
        .map(|(i, (author, text))| Message {
            item: i.to_string(),
            author: author.into(),
            text: text.into(),
            streaming: false,
        })
        .collect();
}

#[cfg(test)]
mod tests {
    #[test]
    fn review_keeps_the_entire_address_and_port_visible() {
        let host = format!("{}.{}:65535", "a".repeat(63), "b".repeat(63));
        let shown = super::review_address(&host);
        assert!(shown.lines().all(|line| line.len() <= 40));
        assert_eq!(shown.replace('\n', ""), host);
    }
}
