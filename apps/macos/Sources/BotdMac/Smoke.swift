#if DEBUG
import AppKit
import SwiftUI
import ServiceManagement

struct FixtureRegistration: Registrar {
    var status: SMAppService.Status = .enabled
    func register() throws { throw CocoaError(.featureUnsupported) }
    func unregister() async throws { throw CocoaError(.featureUnsupported) }
}
import BotdClient

final class FixtureDefaults: UserDefaults {
    private var values = [String: Any]()
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func object(forKey key: String) -> Any? { values[key] }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
}

@MainActor
enum Smoke {
    static func capture(_ view: NSView?, _ name: String) {
            if let view,
               let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                view.effectiveAppearance.performAsCurrentDrawingAppearance {
                    NSColor.windowBackgroundColor.setFill()
                }
                view.bounds.fill()
                view.displayIgnoringOpacity(view.bounds, in: NSGraphicsContext.current!)
                NSGraphicsContext.restoreGraphicsState()
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: name + ".png"))
            }
    }

    static func run(_ session: Session, _ companion: Companion) -> Bool {
        let args = CommandLine.arguments
        guard args.count >= 3, args[1] == "--fixture", Session.socket.hasPrefix("/tmp/mac-test-") else { return false }
        let mode = args[2]
        NSApp.appearance = NSAppearance(named: ["paired","remote","welcome-dark"].contains(mode) ? .darkAqua : .aqua)
        Task {
            var saved: Credentials?
            var records: Data?
            session.readSaved = { records }
            session.writeSaved = { records = $0 }
            session.saveHost = { saved = $0 }
            session.loadHost = { saved }
            if mode == "kit-form" { await kitForm(session); return }
            let switching = mode == "nas" || mode == "macbook"
            let preview = ["welcome", "welcome-dark", "local", "remote"].contains(mode)
            if mode.hasPrefix("managed-") && mode != "managed-viewer" {
                await runtime(session, mode, companion)
                return
            }
            if preview {
                session.start()
                if mode == "local" { session.setup = .local }
                if mode == "remote" { session.setup = .remote }
            } else if mode == "managed-viewer" {
                session.connect(managed: true)
            } else if mode == "no-pair" {
                session.connect()
            } else if mode == "paired" || mode == "paired-directory" || mode.hasPrefix("tls-") || switching {
                session.connect(pairing: readLine())
            } else if mode == "owned" {
                session.connect(executable: URL(fileURLWithPath: args[3]))
            } else {
                session.connect(local: true)
            }
            var oldKey: SidebarKey?
            var oldHost: HostBinding?
            var oldContact: ContactKey?
            if switching || mode == "retry" || mode == "paired" {
                for _ in 0..<150 {
                    if session.error != nil || (session.shellSync == .live && (session.directory != nil || session.lookupProblem != nil)) { break }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                print("first", session.status)
                fflush(stdout)
                if mode == "retry" { _ = readLine() }
                if switching {
                    oldHost = session.binding
                    if let item = session.contacts.first, let key = item.key {
                        oldContact = key
                        await session.toggle(item)
                        print("persisted", session.reloadedKeys().contains(key))
                    }
                    if let host = oldHost, let bot = session.publicRows.first(where: { $0.name == "chief" }) {
                        oldKey = .bot(host, bot.bot)
                    }
                    session.connect(pairing: readLine())
                } else {
                    session.connect(local: mode == "retry")
                }
            }
            for _ in 0..<(preview ? 0 : 400) {
                try? await Task.sleep(for: .milliseconds(100))
                if session.error != nil || (session.shellSync == .live && (session.directory != nil || session.lookupProblem != nil)) { break }
            }
            if mode == "modern" || mode == "tls-modern" { await modern(session, companion, mode); return }
            if mode.hasPrefix("tls-edit-") { await editorProbe(session, mode: mode); return }
            if switching, let host = session.binding, let oldKey,
               let bot = session.publicRows.first(where: { $0.name == "chief" }),
               let id = bot.standingThread {
                if let oldContact, let row = session.liveContact(bot.bot), let key = row.key {
                    print("wrongPinRejected", oldContact.fingerprint != key.fingerprint,
                          "oldUnresolved", !session.contacts.contains(where: { $0.key == oldContact }),
                          "policy", "public")
                    await session.toggle(row)
                    print("savedBoth", session.reloadedKeys() == [oldContact, key])
                }
                session.selection = nil
                session.sidebarSelection = oldKey
                let refused = session.selection == nil
                session.sidebarSelection = .bot(host, bot.bot)
                let routed = session.selection == id && session.chats[id]?.client === session.client
                print("section", session.location, "row", bot.friendlyName, "distinctPins", host.certificate != oldHost?.certificate,
                      "oldRejected", refused, "selected", routed, "bot", bot.bot.rawValue, "thread", id.rawValue)
                session.selection = nil
                session.sidebarSelection = .bot(host, Wire.BotId(rawValue: UUID().uuidString))
                print("unknownRejected", session.selection == nil)
                session.sidebarSelection = .bot(host, bot.bot)
            }
            try? await Task.sleep(for: .seconds(1))
            if session.status == "Connected", session.binding?.certificate == nil {
                print("transient", !session.contacts.isEmpty && session.contacts.allSatisfy { $0.key == nil })
            }
            if switching, let id = session.selection {
                print("liveStandingThread", session.chats[id]?.live == true)
            }
            let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            let title = NSApp.windows.first(where: { $0.isVisible && $0.frame.width >= 740 })?.title
            print("brand", name ?? "-", "window", title ?? "-", "statusItem", companion.item?.button?.accessibilityLabel() ?? "-")
            print(mode, session.status, session.source, session.error?.title ?? "", "bots", session.shell?.bots?.count ?? 0,
                  "threads", session.shell?.threads.count ?? 0)
            if let server = session.owned { print("child", server.process.processIdentifier, server.home) }
            let main = NSApp.windows.first(where: { $0.isVisible && $0.frame.width >= 740 })
            capture(main?.contentView, mode)
            if mode == "directory" || mode == "paired-directory" {
                print("isolated", session.localManagement.isEmpty == (mode == "paired-directory")
                      && session.contacts.isEmpty && session.quick == nil && session.selection == nil)
                if let host = session.binding, let thread = session.shell?.threads.first(where: { $0.bot == nil }) {
                    session.sidebarSelection = .thread(host, thread.id)
                    for _ in 0..<50 {
                        if session.chats[thread.id]?.live == true { break }
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    print("existingSession", session.chats[thread.id]?.live == true)
                }
                if mode == "directory" {
                    let icons = NSHostingView(rootView: HStack(spacing: 24) {
                        ForEach(AvatarStyle.allCases, id: \.self) { style in
                            VStack { BotFace(style: style, online: true); Text(style.rawValue.capitalized) }
                        }
                        VStack { BotFace(); Text("Still") }
                    }.padding(24))
                    icons.setFrameSize(icons.fittingSize)
                    icons.layoutSubtreeIfNeeded()
                    capture(icons, "avatars")
                }
            }
            if mode == "missing", let problem = session.error {
                let board = NSPasteboard.withUniqueName()
                defer { board.releaseGlobally() }
                print("collapsed", !problem.expanded)
                problem.expanded = true
                problem.copy(to: board)
                try? await Task.sleep(for: .milliseconds(300))
                print("copied", board.string(forType: .string) == problem.details, "confirmed", problem.copied == true)
                capture(main?.contentView, "details")
                problem.expanded = false
                let privateError = BotdError(.invalidCode, "botd-pair://private:7443?code=SECRET&fp=xyz bdt_SECRET payload password")
                let redacted = Problem.connection(privateError, route: .remote)
                redacted.copy(to: board)
                let value = board.string(forType: .string) ?? ""
                print("redacted", value.contains("invalid_code") && !["SECRET","private:","payload","password","botd-pair://"].contains(where: value.contains))
            }
            if let id = session.quick, let bot = session.contacts.first(where: { $0.standingThread == id }) {
                print("selectedChief", session.selection == id, "live", session.chats[id]?.live == true)
                print("chiefFirst", bot.name == "chief" && session.selection == id && session.chats[id]?.live == true)
            }
            if let bot = session.localManagement.first(where: { $0.name == "chief" }), let client = session.client {
                if mode == "owned", let server = session.owned, server.process.isRunning,
                   session.binding?.certificate == nil {
                    let editor = BotEdit(bot, client: client)
                    session.editor = editor
                    editor.drafts[.description] = "Disposable Chief description"
                    await editor.save(session)
                    for _ in 0..<60 {
                        if session.shell?.bots?.first(where: { $0.id == bot.id })?.description == editor.drafts[.description] { break }
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    print("editor", editor.result ?? "failed", "observed", session.shell?.bots?.first(where: { $0.id == bot.id })?.description == editor.drafts[.description])
                    capture(main?.contentView, "editor")
                    session.editor = nil
                    try? await Task.sleep(for: .milliseconds(400))
                }
                if mode == "attach", let thread = session.shell?.threads.first(where: { $0.bot == nil }) {
                    session.selection = thread.id
                    try? await Task.sleep(for: .milliseconds(450))
                    capture(main?.contentView, "transcript")
                }
            }
            if mode.hasPrefix("tls-") || mode.hasPrefix("socket-") {
                print("unsupported", session.directory == .unsupported, "empty", session.directory == .available([]),
                      "public", session.publicRows.map(\.name), "avatar", session.publicRows.first?.avatar?.rawValue ?? "poster")
                if let row = session.publicRows.first, let client = session.client {
                    print("pin", row.key?.fingerprint == session.binding?.certificate, "role", row.role)
                    if row.role == .observer {
                        if let id = row.standingThread, let chat = session.chats[id], chat.live {
                            chat.draft = "Observer fixture draft"
                            chat.send()
                            for _ in 0..<50 {
                                if !chat.sending { break }
                                try? await Task.sleep(for: .milliseconds(20))
                            }
                            print("blockedBeforeSDK", !chat.sending && chat.sendCalls == 0 && chat.problem != nil && !chat.draft.isEmpty)
                            chat.problem = nil
                            chat.draft = ""
                        }
                        do { _ = try await client.contactThread(row); print("observerRejected false") }
                        catch { print("observerRejected", (error as? BotdError)?.code == .forbidden) }
                    } else {
                        let target = try? await client.contactThread(row)
                        print("target", target != nil && target == row.standingThread)
                    }
                    session.address = "hid@" + session.alias
                    await session.findBot()
                    print("partialEmpty", session.exact == nil && session.lookupProblem != nil)
                    session.address = "hidden@" + session.alias
                    await session.findBot()
                    if let exact = session.exact, let id = exact.standingThread {
                        for _ in 0..<60 {
                            if session.chats[id]?.live == true { break }
                            try? await Task.sleep(for: .milliseconds(100))
                        }
                        print("private", exact.name, "avatar", exact.avatar?.rawValue ?? "poster",
                              "opened", session.selection == id && session.chats[id]?.thread?.stream.thread?.id == id,
                              "listed", session.publicRows.contains(exact))
                        capture(main?.contentView, mode + "-exact")
                        print("noAutomaticSave", records == nil)
                        await session.toggle(exact)
                        if let key = exact.key {
                            session.restoreContacts()
                            if let restored = session.saved.first, restored.key == key, restored.address == exact.address {
                                session.connect()
                                for _ in 0..<100 {
                                    if session.error != nil || (session.shellSync == .live && session.directory != nil) { break }
                                    try? await Task.sleep(for: .milliseconds(100))
                                }
                                print("freshClient", session.client != nil && session.client !== client && session.exact == nil
                                      && session.saved.contains(restored) && session.quick != nil)
                                await session.findBot(matching: restored)
                                for _ in 0..<60 {
                                    if session.chats[id]?.live == true { break }
                                    try? await Task.sleep(for: .milliseconds(100))
                                }
                                print("restoredExact", session.selection == id && session.exact?.key == key
                                      && session.exact?.address == exact.address && session.chats[id]?.live == true
                                      && session.chats[id]?.thread?.stream.thread?.id == id)
                                try? await Task.sleep(for: .milliseconds(200))
                                capture(main?.contentView, mode + "-saved")
                                if let chiefKey = row.key {
                                    let stale = SavedContact(key: chiefKey, address: exact.address, log: session.binding?.log)
                                    session.saved = [stale]
                                    session.selection = nil
                                    session.exact = nil
                                    await session.findBot(matching: stale)
                                    print("changedIdentityRejected", session.selection == nil && session.exact == nil && session.lookupProblem != nil)
                                    session.restoreContacts()
                                    await session.findBot(matching: restored)
                                }
                                if let current = session.exact { await session.toggle(current) }
                                print("removedExact", session.reloadedKeys().isEmpty)
                            }
                        } else {
                            print("socketNeverSaved", records == nil && session.saved.isEmpty)
                        }
                    }
                }
            }
            if mode != "retry" && mode != "managed-viewer" && !preview {
                let button = companion.item!.button!
                button.appearance = NSApp.appearance
                if let bitmap = button.bitmapImageRepForCachingDisplay(in: button.bounds) {
                    button.cacheDisplay(in: button.bounds, to: bitmap)
                    try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: mode + "-icon.png"))
                }
                button.performClick(nil)
                try? await Task.sleep(for: .milliseconds(350))
                print("panel", companion.panel.isShown, "template", button.image!.isTemplate)
                if let view = companion.panel.contentViewController?.view,
                   let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                    view.effectiveAppearance.performAsCurrentDrawingAppearance {
                        NSColor.windowBackgroundColor.setFill()
                    }
                    view.bounds.fill()
                    view.displayIgnoringOpacity(view.bounds, in: NSGraphicsContext.current!)
                    NSGraphicsContext.restoreGraphicsState()
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: mode + "-menu.png"))
                    let window = view.window!
                    print("focus", window.firstResponder is NSTextView)
                    if let id = session.quick { session.chats[id]?.draft = "Fixture draft" }
                    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                        charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
                    window.sendEvent(event)
                    try? await Task.sleep(for: .milliseconds(200))
                    print("escape", !companion.panel.isShown)
                    if companion.panel.isShown { button.performClick(nil) }
                    button.performClick(nil)
                    try? await Task.sleep(for: .milliseconds(200))
                    if let id = session.quick, let chat = session.chats[id] {
                        print("reopened", companion.panel.isShown, "draft", chat.draft == "Fixture draft", "write", session.canWrite)
                        companion.expand()
                        print("shared", session.selection == id && session.chats[id] === chat)
                    }
                }
            }
            fflush(stdout)
            NSApp.terminate(nil)
        }
        return true
    }
}
#endif
