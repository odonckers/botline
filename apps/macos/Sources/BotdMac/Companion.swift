import BotlineUI
import SwiftUI
import BotdClient

@MainActor
final class Companion: NSObject {
    let session: Session
    let panel = NSPopover()
    var item: NSStatusItem?
    var openMain: () -> Void = {}

    init(session: Session) {
        self.session = session
        super.init()
        panel.behavior = .transient
        panel.animates = false
    }

    func showIcon(_ visible: Bool) {
        if !visible {
            panel.performClose(nil)
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
        } else if item == nil {
            item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            guard let button = item?.button else { return }
            // First path of botd/site/public/logo.svg, scaled from the 32-point icon grid.
            let face = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
                let path = NSBezierPath(roundedRect: NSRect(x: 2, y: 4, width: 28, height: 24), xRadius: 6, yRadius: 6)
                path.appendRect(NSRect(x: 8, y: 9, width: 6, height: 9))
                path.appendRect(NSRect(x: 18, y: 14, width: 6, height: 4))
                path.windingRule = .evenOdd
                path.transform(using: AffineTransform(scale: 18.0 / 32))
                NSColor.black.setFill()
                path.fill()
                return true
            }
            face.isTemplate = true
            button.image = face
            button.setAccessibilityLabel("Botline")
            button.toolTip = "Botline"
            button.target = self
            button.action = #selector(toggle)
        }
    }

    @objc func toggle() {
        if panel.isShown { panel.performClose(nil); return }
        guard let button = item?.button else { return }
        if session.quick == nil { session.reloadDirectory() }
        panel.contentViewController = NSHostingController(rootView: QuickChat(session: session, owner: self))
        panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        panel.contentViewController?.view.window?.makeKey()
    }

    func expand() {
        if let id = session.quick { session.setup = nil; session.selection = id }
        panel.performClose(nil)
        NSApp.activate(ignoringOtherApps: true)
        openMain()
    }
}

struct QuickChat: View {
    @Bindable var session: Session
    unowned let owner: Companion

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let id = session.quick, let row = session.contacts.first(where: { $0.standingThread == id }) {
                    BotFace(style: row.avatar.flatMap { AvatarStyle(rawValue: $0.rawValue) }, online: session.status == "Connected")
                }
                VStack(alignment: .leading) {
                    Text(session.quick.map(session.title(for:)) ?? "Botline").font(.headline).lineLimit(1)

                    Text((session.role == .observer ? "Observer · Read only · " : "") + (session.binding == nil ? "" : session.location + " · ") + session.status)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Button("Open in Botline", systemImage: "arrow.up.right.square") { owner.expand() }.labelStyle(.iconOnly).buttonStyle(BotlineButtonStyle(.icon)).help("Open in Botline").keyboardShortcut("o")
            }.padding(BotlineTheme.gap)
            Divider()
            if session.setup != nil && session.client == nil {
                Spacer()
                Text("Choose a server in Botline to get started.").foregroundStyle(.secondary)
                Spacer()
            } else if let error = session.error {
                Spacer()
                ScrollView { ProblemView(problem: error).padding() }
                Button(error.requiresPairing ? "Pair again" : "Retry") {
                    if error.requiresPairing { session.setup = .remote; owner.expand() }
                    else { session.retry() }
                }.padding(.bottom)
                Spacer()
            } else if let id = session.quick, let chat = session.chats[id] {
                if let problem = session.interruption { ProblemView(problem: problem).padding() }
                Transcript(chat: chat, session: session, compact: true)
            } else if let shell = session.shell {
                let choices = session.contacts.compactMap(\.standingThread) + shell.threads.filter { $0.bot == nil && !$0.archived }.map(\.id)
                List(choices, id: \.self) { id in
                    Button(session.title(for: id)) { session.quick = id }
                }.overlay { if choices.isEmpty { Text("No conversations available") } }
            } else {
                Spacer()
                ProgressView()
                Spacer()
            }
        }.frame(width: 344, height: 520)
            .onExitCommand { owner.panel.performClose(nil) }
    }
}
