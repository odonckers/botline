import SwiftUI
import BotdClient

@main
struct BotdMac: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @Environment(\.openWindow) var openWindow
    @AppStorage("showMenu") var showMenu = true
    var body: some Scene {
        Window("Botline", id: "main") {
            Group {
                if delegate.session.setup != nil { Setup(session: delegate.session) }
                else { Browser(session: delegate.session) }
            }
                .onAppear { delegate.companion.openMain = { openWindow(id: "main") } }
                .frame(minWidth: 740, minHeight: 450)
        }
        .defaultSize(width: 960, height: 640)
        Settings {
            Form {
                Toggle("Show Botline in the menu bar", isOn: $showMenu)
                .onChange(of: showMenu) { _, visible in delegate.companion.showIcon(visible) }
                Button("Server Settings…") {
                    delegate.session.setup = .welcome
                    openWindow(id: "main")
                }.disabled(delegate.session.owned != nil)
            }.padding(24).frame(width: 350)
        }
    }
}

@MainActor
final class Delegate: NSObject, NSApplicationDelegate {
    let session: Session = {
        #if DEBUG
        if CommandLine.arguments.dropFirst().first == "--fixture" {
            if let mode = CommandLine.arguments.dropFirst(2).first, mode.hasPrefix("managed-"),
               let runtime = ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"],
               runtime.hasPrefix("/tmp/mac-test-") {
                let root = URL(fileURLWithPath: runtime).deletingLastPathComponent()
                let contents = mode == "managed-viewer" ? root.deletingLastPathComponent().appendingPathComponent("Contents") : Bundle.main.bundleURL.appendingPathComponent("Contents")
                let fixture = ManagedServer(registrar: FixtureRegistration(status: mode == "managed-disabled" ? .notRegistered : .enabled), contents: contents, root: root, permitted: true)
                return Session(defaults: FixtureDefaults(), service: fixture)
            }
            return Session(defaults: FixtureDefaults())
        }
        #endif
        return Session()
    }()
    lazy var companion = Companion(session: session)
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        companion.showIcon(UserDefaults.standard.object(forKey: "showMenu") as? Bool ?? true)
        #if DEBUG
        if Smoke.run(session, companion) { return }
        #endif
        session.start()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { companion.item == nil }
    func applicationWillTerminate(_ notification: Notification) {
        session.owned?.stop()
    }
}

struct Browser: View {
    @Bindable var session: Session
    @State private var query = ""
    @State private var direct = false

    var body: some View {
        NavigationSplitView {
            Group {
                if session.shell != nil, session.role != nil {
                    List(selection: $session.sidebarSelection) {
                        ContactSections(session: session, query: query)
                        if let binding = session.binding, session.shell?.threads.contains(where: { $0.bot == nil }) == true {
                            Section("Sessions") {
                                ForEach(session.shell?.threads.filter { $0.bot == nil && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)) } ?? [], id: \.id) { thread in
                                    Label(thread.title.isEmpty ? "Untitled" : thread.title, systemImage: "bubble.left")
                                        .lineLimit(1).tag(SidebarKey.thread(binding, thread.id))
                                }
                            }
                        }
                    }
                    .id(session.client.map(ObjectIdentifier.init))
                    .safeAreaInset(edge: .top) {
                        HStack {
                            TextField("Search", text: $query).textFieldStyle(.roundedBorder)
                                .accessibilityLabel("Search contacts and sessions")
                            Button("Open by address", systemImage: "plus") { direct.toggle() }
                                .labelStyle(.iconOnly).help("Open by address")
                                .disabled(session.directory == nil || session.directory == .unsupported)
                                .popover(isPresented: $direct) {
                                    HStack {
                                        TextField("bot@server", text: $session.address)
                                            .onSubmit { direct = false; Task { await session.findBot() } }
                                        Button("Open") { direct = false; Task { await session.findBot() } }
                                            .disabled(session.finding || session.address.isEmpty)
                                    }.padding().frame(width: 260)
                                }
                        }.padding(.horizontal, 12).padding(.vertical, 7)
                    }
                } else {
                    Color.clear
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 250)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading) {
                    HStack {
                        Text(session.source).font(.headline).lineLimit(1)
                        Spacer()
                        Button("Refresh bots", systemImage: "arrow.clockwise") { session.reloadDirectory() }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                    if session.role == .observer { Label("Observer · Read only", systemImage: "eye") }
                    Label(session.status, systemImage: session.status == "Connected" ? "checkmark.circle.fill" : "network")
                        .foregroundStyle(session.status == "Connected" ? Color.green : .secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).padding().background(.bar)
            }
        } detail: {
            if let error = session.error {
                recovery(error)
            } else if let id = session.selection, let chat = session.chats[id] {
                Transcript(chat: chat, session: session).id(id)
                    .navigationSubtitle(session.title(for: id))
                    .toolbar {
                        if let row = session.contacts.first(where: { $0.standingThread == id }) {
                            ToolbarItem(placement: .navigation) {
                                BotFace(style: row.avatar.flatMap { AvatarStyle(rawValue: $0.rawValue) }, online: session.status == "Connected")
                            }
                        }
                    }
            } else if session.shell != nil {
                if session.contacts.isEmpty {
                    VStack(alignment: .leading, spacing: 16) {
                        if let issue = session.lookupProblem {
                            ProblemView(problem: issue)
                            Button("Retry") { session.reloadDirectory() }
                        } else if session.directory == .unsupported {
                            ProblemView(problem: session.directoryProblem)
                        } else if session.directory == nil {
                            ProgressView("Looking for bots…")
                        } else if session.route == .managed && session.needsProfile {
                            Label("Choose a model to start chatting", systemImage: "cpu").font(.headline)
                            Text("Storage is ready. This Mac has no model set up yet. You can also connect to a server that already has one.")
                        } else if session.route == .managed {
                            Label("Start a conversation", systemImage: "bubble.left.and.bubble.right").font(.headline)
                            Text("Enter your bot’s name on this Mac. New servers start with Chief.")
                            HStack {
                                TextField("Bot name", text: $session.address).accessibilityLabel("Local bot name")
                                Button("Open chat") { Task { await session.openLocalName() } }
                                    .disabled(session.finding || session.address.isEmpty).buttonStyle(.borderedProminent)
                            }
                        } else {
                            Label("No public bots", systemImage: "person.crop.circle").font(.headline)
                            Text("Enter an exact address in Contacts or ask the server owner which bots are available.")
                                .foregroundStyle(.secondary)
                        }
                        if let thread = session.shell?.threads.first(where: { $0.bot == nil && !$0.archived }) {
                            Button("Open " + (thread.title.isEmpty ? "session" : thread.title)) {
                                session.selection = thread.id
                            }.lineLimit(1).buttonStyle(.borderedProminent)
                        } else if session.owned == nil {
                            Button("Server Settings…") { session.setup = .welcome }
                        }
                    }.frame(maxWidth: 360).padding()
                } else {
                    ContentUnavailableView("Choose a conversation", systemImage: "bubble.left.and.bubble.right",
                        description: Text("Select an available bot or session in the sidebar."))
                }
            } else {
                ProgressView(session.status)
            }
        }
        .safeAreaInset(edge: .top) {
            if let problem = session.interruption { ProblemView(problem: problem).padding() }
        }
        .inspector(isPresented: Binding(get: { session.editor != nil || session.showingRemote }, set: { if !$0 { session.editor = nil; session.showingRemote = false } })) {
            if session.showingRemote, let edit = session.remoteEdit {
                RemoteSettings(edit: edit, session: session).id(ObjectIdentifier(edit))
                    .inspectorColumnWidth(min: 320, ideal: 340, max: 475)
            } else if let editor = session.editor {
                BotSettings(edit: editor, session: session).id(editor.id)
                    .inspectorColumnWidth(min: 320, ideal: 355, max: 475)
            }
        }
        .toolbar {
            if session.remoteTarget != nil {
                Button("Bot Settings", systemImage: "sidebar.right") { session.inspectRemote() }
            } else if let thread = session.selection, let client = session.client,
               let bot = session.localManagement.first(where: { $0.standingThread == thread }),
               session.liveContact(bot.id)?.standingThread == thread {
                Button("Bot Settings", systemImage: "sidebar.right") { session.editor = session.editor == nil ? BotEdit(bot, client: client) : nil }
            }
            if session.owned == nil {
                Button("Server Settings", systemImage: "server.rack") { session.setup = .welcome }
            }
        }
    }

    func recovery(_ message: Problem) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ProblemView(problem: message)
                if !message.requiresPairing && session.route != nil {
                    Button("Retry") { session.retry() }.keyboardShortcut(.defaultAction)
                }
                Divider()
                if session.route == .remote {
                    Button(message.requiresPairing ? "Pair again…" : "Edit server…") { session.setup = .remote }
                } else if session.route == .external {
                    Text("Run botd locally").font(.headline)
                    Text("Install if needed, start the server in Terminal and retry.")
                    Text("brew install odonckers/tap/botd\nbotd serve")
                        .font(.body.monospaced()).textSelection(.enabled)
                    Link("Installation guide", destination: URL(string: "https://github.com/odonckers/botd/blob/main/docs/install.md")!)
                }
                Button("Choose a Server…") { session.setup = .welcome }
            }.frame(maxWidth: 430).padding(24)
        }
    }
}
