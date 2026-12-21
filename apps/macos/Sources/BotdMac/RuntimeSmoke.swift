#if DEBUG
import SwiftUI

extension Smoke {
    static func runtime(_ session: Session, _ mode: String, _ companion: Companion) async {
        let service = session.service
        func screenshot(_ label: String) async {
            try? await Task.sleep(for: .milliseconds(450))
            let view = NSApp.windows.first { $0.isVisible && $0.frame.width >= 740 }?.contentView
            if label.hasPrefix("botline-"), let window = view?.window {
                let inspector = label == "botline-inspector"
                window.setFrame(NSRect(x: 110, y: 110, width: inspector ? 1180 : 930, height: inspector ? 620 : 550), display: true)
                view?.superview?.layoutSubtreeIfNeeded()
                print("Capture", label, window.frame.size, view?.superview?.bounds.size ?? .zero)
                capture(view?.superview, label)
            } else { capture(view, label) }
        }
        session.setup = .local
        service.refresh()
        print("Package", service.check, "registration", service.stateLabel, "health", service.health)
        await screenshot(mode + "-setup")
        defer { fflush(stdout); NSApp.terminate(nil) }
        guard service.check == .compatible && service.status == .enabled else { return }
        session.connect(managed: true)
        for _ in 0..<300 {
            if session.error != nil || (service.health == .ready && session.directory != nil) { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        print("Health", service.health, "connected", session.status, "noProfile", session.needsProfile)
        await screenshot(mode + "-start")
        guard service.health == .ready && !session.needsProfile else { return }
        if mode == "managed-visual" {
            guard let id = session.quick, session.selection == id, let chat = session.chats[id],
                  let bot = session.localManagement.first(where: { $0.standingThread == id }),
                  session.alias == "studio" else { print("Missing Chief", session.contacts.count); return }
            for (prompt, expected) in [("Which hikes are close by for Saturday?", "Three trails"),
                                       ("Where can we refill water?", "Fern Lake has"),
                                       ("Let’s take Fern Lake. What should I pack?", "Bring a bottle")] {
                for _ in 0..<60 where !chat.live || chat.sending { try? await Task.sleep(for: .milliseconds(100)) }
                chat.draft = prompt
                chat.send()
                for _ in 0..<100 where chat.preview?.hasPrefix(expected) != true { try? await Task.sleep(for: .milliseconds(100)) }
                guard chat.preview?.hasPrefix(expected) == true else { print("Reply missing", chat.sendCalls); return }
            }
            let main = NSApp.windows.first { $0.isVisible && $0.frame.width >= 740 }
            func fit(_ width: CGFloat, _ height: CGFloat) {
                guard let main else { return }
                main.maxSize = NSSize(width: width, height: height)
                main.setFrame(NSRect(x: 120, y: 120, width: width, height: height), display: true)
                print("Window", main.frame.size, main.minSize, main.styleMask.contains(.fullScreen))
            }
            fit(930, 550)
            main?.center()
            main?.makeKeyAndOrderFront(nil)
            chat.draft = "Include a map too"
            for (appearance, label) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark"), (.accessibilityHighContrastAqua, "contrast")] {
                NSApp.appearance = NSAppearance(named: appearance)
                await screenshot("botline-" + label)
                companion.panel.appearance = NSApp.appearance
                companion.item?.button?.appearance = NSApp.appearance
                companion.item?.button?.performClick(nil)
                companion.panel.contentViewController?.view.appearance = NSApp.appearance
                try? await Task.sleep(for: .milliseconds(550))
                guard companion.panel.isShown, let view = companion.panel.contentViewController?.view else { return }
                let actual = view.effectiveAppearance.name
                print("Popover", label, actual.rawValue)
                if actual == appearance {
                    capture(view, "botline-menu-" + label)
                } else if label == "contrast" {
                    print("High contrast popover unavailable under current system preferences")
                } else { return }
                companion.expand()
                try? await Task.sleep(for: .milliseconds(250))
            }
            NSApp.appearance = NSAppearance(named: .aqua)
            fit(1180, 620)
            session.editor = BotEdit(bot, client: chat.client)
            await screenshot("botline-inspector")
            print("Shared", session.selection == id && session.chats[id] === chat && chat.draft == "Include a map too", "contacts", session.contacts.count, "sends", chat.sendCalls)
            return
        }
        session.address = "Chief"
        await session.openLocalName()
        guard let id = session.selection, let chat = session.chats[id] else {
            print("No authorized conversation", session.lookupProblem?.title ?? ""); return
        }
        for _ in 0..<100 {
            if chat.live { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        print("Standing", chat.live, "id", id.rawValue)
        guard chat.live else { return }
        if mode == "managed-chat" {
            chat.draft = "Hello, Chief!"
            chat.send()
        }
        for _ in 0..<180 {
            let items = chat.thread?.stream.thread?.items ?? []
            let sent = items.contains { $0.content.userMessage?.text == "Hello, Chief!" }
            let reply = items.contains { item in
                if case .assistantMessage(let value) = item.content.harness {
                    return value.text == "Hello! Your local Botline test is ready."
                }
                return false
            }
            if sent && reply {
                print("Verified transcript", mode, "sendCalls", chat.sendCalls)
                break
            }
            if let problem = chat.problem { print("Conversation failure", problem.title); break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        await screenshot(mode)
    }
}
#endif
