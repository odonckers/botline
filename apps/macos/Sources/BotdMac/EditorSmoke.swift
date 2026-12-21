#if DEBUG
import SwiftUI
import BotdClient

extension Smoke {
    static func editorProbe(_ session: Session, mode: String) async {
        defer { fflush(stdout); NSApp.terminate(nil) }
        let legacy = mode.hasSuffix("legacy")
        let main = NSApp.windows.first { $0.isVisible && $0.frame.width >= 740 }
        func screenshot(_ name: String) async {
            try? await Task.sleep(for: .milliseconds(450))
            main?.setFrame(NSRect(x: 110, y: 110, width: 1180, height: 620), display: true)
            main?.contentView?.superview?.layoutSubtreeIfNeeded()
            capture(main?.contentView?.superview, name)
        }
        session.inspectRemote()
        if mode.hasSuffix("observer") {
            guard session.role == .observer, session.contacts.count == 1, session.remoteEdit == nil,
                  !session.showingRemote, session.remoteTarget == nil else { return }
            await screenshot("editor-observer")
            print("UI PASS observer")
            return
        }
        guard let edit = session.remoteEdit else { print("No operator target"); return }
        for _ in 0..<80 where !edit.loaded && edit.problem == nil { try? await Task.sleep(for: .milliseconds(100)) }
        if legacy {
            guard edit.legacy, !edit.valid, edit.form == nil else { return }
            await screenshot("editor-legacy")
            print("UI PASS legacy")
            return
        }
        guard edit.form?.atomicDescriptionAvatar == true, edit.loaded else { print("No form"); return }
        edit.text = "Trail planning and packing lists"
        edit.avatar = "blink"
        guard edit.valid, edit.edits.count == 2 else { return }
        do {
            _ = try await edit.client.readBotSettings(bot: edit.bot)
            await edit.save(session)
            guard edit.problem?.details.contains("config_conflict") == true, !edit.valid,
                  edit.text != nil, edit.avatar == "blink" else { print("Missing conflict"); return }
            await screenshot("editor-conflict")
            await edit.load(session)
            guard edit.review && edit.valid && edit.edits.count == 2 else { return }
            await edit.save(session)
            guard edit.saved, edit.form?.description == edit.text, edit.form?.avatar?.value == "blink" else { print("Save failed"); return }
            await screenshot("editor-current")
            edit.text = nil
            edit.avatar = nil
            await edit.save(session)
            guard edit.saved, edit.form?.description == nil, edit.form?.avatar?.value == nil else { return }
            print("UI PASS current conflict preserved, confirmed pair, clear both")
        } catch { print("Probe failed") }
    }
}
#endif
