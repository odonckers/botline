#if DEBUG
import AppKit
import BotdClient

extension Smoke {
    static func kitForm(_ session: Session) async {
        defer { fflush(stdout); NSApp.terminate(nil) }
        session.setup = .remote
        try? await Task.sleep(for: .milliseconds(650))
        guard let main = NSApp.windows.first(where: { $0.isVisible && $0.frame.width >= 740 }) else { return }
        func shot(_ name: String) async {
            try? await Task.sleep(for: .milliseconds(300))
            main.setFrame(NSRect(x: 110, y: 100, width: 870, height: 660), display: true)
            main.contentView?.superview?.layoutSubtreeIfNeeded()
            capture(main.contentView?.superview, name)
        }
        session.remoteInput = "nas.example.com:7443"
        await shot("address")
        func tab(back: Bool) async {
            let value = back ? "\u{19}" : "\t"
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: back ? .shift : [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: main.windowNumber, context: nil,
                characters: value, charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!
            main.sendEvent(event)
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard (main.firstResponder as? NSTextView)?.string == session.remoteInput else { print("No address focus"); return }
        await tab(back: false)
        let moved = (main.firstResponder as? NSTextView)?.string == ""
        await shot("link-focus")
        await tab(back: true)
        let restored = (main.firstResponder as? NSTextView)?.string == session.remoteInput
        print("focus traversal", moved, restored)
        session.remoteInput = "nas.example.com"
        await shot("invalid")
        if session.remoteInput == "nas.example.com", session.client == nil { print("PASS form") }
    }

    static func modern(_ session: Session, _ companion: Companion, _ mode: String) async {
        defer { fflush(stdout); NSApp.terminate(nil) }
        func wait(_ ms: Int = 350) async { try? await Task.sleep(for: .milliseconds(ms)) }
        await wait()
        guard let main = NSApp.windows.first(where: { $0.isVisible && $0.frame.width >= 740 }),
              let id = session.quick, id == session.selection, let chat = session.chats[id],
              chat.live, session.alias == "studio", session.contacts.count == 4 else { print("missing fixture", session.status); return }
        let panel = companion.panel
        func shot(_ name: String) async {
            await wait()
            let frame = NSRect(x: 110, y: 100, width: name == "wide" ? 1280 : 930, height: name == "long" ? 860 : 550)
            main.setFrame(frame, display: true)
            await wait(75)
            if main.frame != frame { main.setFrame(frame, display: true) }
            main.contentView?.superview?.layoutSubtreeIfNeeded()
            capture(main.contentView?.superview, name)
        }
        func openPanel() async -> NSWindow? {
            panel.appearance = NSApp.appearance
            companion.item?.button?.appearance = NSApp.appearance
            companion.item?.button?.performClick(nil)
            panel.contentViewController?.view.appearance = NSApp.appearance
            await wait()
            guard panel.isShown else { return nil }
            return panel.contentViewController?.view.window
        }
        func key(_ window: NSWindow, _ code: UInt16, command: Bool = false) {
            let value = code == 53 ? "\u{1b}" : "\r"
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command ? .command : [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: value, charactersIgnoringModifiers: value,
                isARepeat: false, keyCode: code)!
            if command { print("command handled", window.performKeyEquivalent(with: event)) }
            else { window.sendEvent(event) }
        }
        func clickSend(_ window: NSWindow, menu: Bool = false) {
            guard let view = panel.contentViewController?.view else { return }
            let point = view.convert(NSPoint(x: menu ? 40 : view.bounds.width - 36, y: view.isFlipped ? view.bounds.height - 36 : 36), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                window.sendEvent(event)
            }
        }
        if mode == "tls-modern" {
            guard session.role == .observer, !session.canWrite, chat.preview?.hasPrefix("Bring") == true else { return }
            await shot("observer")
            guard let window = await openPanel(), !(window.firstResponder is NSTextView) else { return }
            capture(panel.contentViewController?.view, "observer-menu")
            chat.draft = "Unsent observer draft"
            await wait()
            key(window, 36, command: true)
            clickSend(window)
            await wait()
            if chat.sendCalls == 0 && chat.draft == "Unsent observer draft" && chat.problem == nil { print("PASS tls-modern observer send blocked") }
            return
        }
        guard session.canWrite, chat.preview == nil else { return }
        guard let binding = session.binding, let other = session.contacts.first(where: { $0.name == "atlas" }),
              let chief = session.contacts.first(where: { $0.name == "chief" }) else { return }
        session.sidebarSelection = .bot(binding, other.bot)
        guard session.selection == other.standingThread, session.quick == id else { return }
        await shot("selected")
        session.sidebarSelection = .bot(binding, chief.bot)
        guard session.selection == id && session.chats[id] === chat else { return }
        print("PASS selection")
        await shot("empty")
        guard let window = await openPanel(), window.firstResponder is NSTextView else { print("focus missing"); return }
        print("focus true")
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { note in
            guard let menu = note.object as? NSMenu else { return }
            MainActor.assumeIsolated {
                print("contact menu", menu.items.contains { $0.title == "Copy address" })
                menu.cancelTracking()
            }
        }
        clickSend(window, menu: true)
        await wait()
        NotificationCenter.default.removeObserver(observer)
        print("menu focus", window.firstResponder is NSTextView)

        chat.draft = "Please wait"
        chat.sending = true
        await wait()
        capture(panel.contentViewController?.view, "loading")
        key(window, 36, command: true)
        clickSend(window)
        await wait()
        guard chat.sendCalls == 0 && chat.draft == "Please wait" else { return }
        print("PASS loading blocks submit")
        chat.sending = false
        for (index, pair) in [("Which hikes are close by for Saturday?", "Three trails"),
                              ("Where can we refill water?", "Fern Lake has"),
                              ("Let’s take Fern Lake. What should I pack?", "Bring a bottle")].enumerated() {
            chat.draft = pair.0
            await wait(250)
            if index == 2 { clickSend(window) } else { key(window, 36, command: index == 1) }
            for _ in 0..<70 where chat.preview?.hasPrefix(pair.1) != true { await wait(100) }
            print("action", index, "calls", chat.sendCalls, "draftEmpty", chat.draft.isEmpty)
            guard chat.preview?.hasPrefix(pair.1) == true, chat.sendCalls == index + 1 else { return }
        }
        chat.draft = "Include a map too"
        await wait()
        capture(panel.contentViewController?.view, "menu-light")
        key(window, 53)
        await wait()
        guard !panel.isShown, chat.draft == "Include a map too" else { return }
        await shot("light")
        await shot("wide")
        NSApp.appearance = NSAppearance(named: .accessibilityHighContrastAqua)
        await shot("contrast")
        NSApp.appearance = NSAppearance(named: .darkAqua)
        await shot("dark")
        guard await openPanel() != nil, session.chats[id] === chat, chat.draft == "Include a map too" else { return }
        capture(panel.contentViewController?.view, "menu-dark")
        chat.draft = "Add a map and mark the picnic tables.\nPlease include the water stop.\nPlan for a short lunch break."
        await wait()
        capture(panel.contentViewController?.view, "multiline")
        companion.expand()
        guard session.selection == id, session.chats[id] === chat, chat.sendCalls == 3 else { return }
        NSApp.appearance = NSAppearance(named: .aqua)
        chat.draft = ""
        // Presentation stress only. No extra request, provider, tool, or persisted message.
        guard var snapshot = chat.thread, let last = snapshot.stream.thread?.items.lastIndex(where: {
            if case .assistantMessage = $0.content.harness { return true }
            return false
        }) else { return }
        let paragraphs = [
            "Start at the east trailhead and follow the blue markers along the water. The first section is flat and shaded, with a short climb just past the bridge.",
            "Bring a bottle and a light shell. The refill station is halfway around the lake, just before the picnic tables. There’s no need to carry a full day’s supply.",
            "For a quieter lunch, walk another five minutes to the small clearing on the north shore. You’ll have a view of the ridge and a little more room to spread out.",
            "On the way back, stay on the lakeside path until the trail splits. The left fork returns to the footbridge. The right fork climbs toward West Ridge and adds about three kilometres.",
            "Allow about two hours for the walk, plus half an hour for lunch. That leaves enough time for a few stops along the shore."
        ]
        snapshot.stream.thread?.items[last].content.harness = .assistantMessage(.init(text: paragraphs.joined(separator: "\n\n")))
        chat.thread = snapshot
        main.maxSize = NSSize(width: 930, height: 860)
        main.setFrame(NSRect(x: 110, y: 100, width: 930, height: 860), display: true)
        await shot("long")
        guard await openPanel() != nil else { return }
        capture(panel.contentViewController?.view, "long-menu")
        companion.expand()
        await wait()
        chat.draft = "Could you add a packing checklist?"
        await wait()
        key(main, 36, command: true)
        for _ in 0..<60 where chat.sendCalls != 4 || !chat.draft.isEmpty { await wait(100) }
        guard chat.sendCalls == 4, chat.draft.isEmpty else { print("main shortcut failed"); return }
        print("PASS modern main-shortcut focus return command-return click escape draft shared empty multiline long")
    }
}
#endif
