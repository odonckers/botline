import BotlineUI
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import BotdClient

@Observable @MainActor
final class BotEdit: Identifiable {
    let bot: Wire.BotSummary
    let client: Client
    var field = BotField.description
    var drafts: [BotField: String]
    var saving = false
    var result: String?
    var problem: Problem?

    init(_ bot: Wire.BotSummary, client: Client) {
        self.bot = bot
        self.client = client
        drafts = [.description: bot.description ?? ""]
    }

    func save(_ session: Session, reset: Bool = false) async {
        guard !saving, session.client === client, session.canWrite, session.binding?.certificate == nil,
              session.localManagement.contains(where: { $0.id == bot.id }),
              let current = session.inventory?.state.value?.bots?.first(where: { $0.id == bot.id }),
              current.name == bot.name else {
            problem = Problem("Settings unavailable", "Reconnect and check your operator access before saving.", "config_binding")
            return
        }
        let change: Wire.ConfigChange
        if reset && field.id != "instructions" {
            change = .unset(.init(file: "bot", key: field.id, name: bot.name))
        } else if let value = drafts[field].flatMap(field.encoded) {
            change = .set(.init(file: "bot", key: field.id, value: value, name: bot.name))
        } else { return }
        saving = true
        result = nil
        problem = nil
        defer { saving = false }
        do {
            guard case .configured(let response) = try await client.request(.configure(.init(change: change)))
            else { throw BotdError(.unexpected, "") }
            switch response.outcome {
            case .changed: result = "Saved on the server"
            case .unchanged: result = "Already up to date"
            case .waiting: result = "Waiting for approval"
            case .other: throw BotdError(.unexpected, "")
            }
        } catch {
            problem = Problem("Couldn’t confirm the change", "Check the server’s settings before trying again.", "configure", cause: error)
        }
    }
}

struct BotSettings: View {
    @Bindable var edit: BotEdit
    let session: Session
    @State private var query = ""
    @State private var reset: Bool?
    @State private var animation: AvatarStyle?
    @State private var preview: NSImage?
    @State private var imageProblem: Problem?
    var field: BotField { edit.field }
    var value: Binding<String> {
        Binding(get: { edit.drafts[field] ?? "" }, set: { edit.drafts[field] = $0; edit.result = nil })
    }
    func matches(_ field: BotField) -> Bool {
        query.isEmpty || (field.id + " " + field.label).localizedCaseInsensitiveContains(query)
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        let root = StillIcon.localDirectory
        panel.directoryURL = root
        panel.allowedContentTypes = [.png]
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        animation = nil
        preview = StillIcon.load(url, in: root)
        imageProblem = preview == nil
            ? Problem("Image unavailable", "Choose a static PNG in the local avatars folder up to 256 KiB and 512 pixels per side.", "icon_validation")
            : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let preview, animation == nil {
                    Image(nsImage: preview).resizable().scaledToFill().frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 7)).accessibilityLabel("Icon preview")
                } else {
                    BotFace(style: animation, online: session.status == "Connected")
                }
                Text(edit.bot.friendlyName).font(.title2.bold())
                Text(session.location).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { session.editor = nil }.buttonStyle(BotlineButtonStyle(.quiet)).keyboardShortcut(.cancelAction).disabled(edit.saving)
            }.padding()
            Divider()
            VStack(spacing: 0) {
                VStack {
                    TextField("Search settings", text: $query).textFieldStyle(.roundedBorder)
                    Picker("Setting", selection: $edit.field) {
                        if !matches(field) { Text(field.label).tag(field) }
                        Section("General") { ForEach(BotField.common.filter(matches)) { Text($0.label).tag($0) } }
                        Section("Advanced · Access") { ForEach(BotField.access.filter(matches)) { Text($0.label).tag($0) } }
                    }
                }.padding().disabled(edit.saving)
                Form {
                    Section(field.label) {
                        if !session.canWrite {
                            Text("Observer · Read only")
                        } else if session.binding?.certificate != nil {
                            Text("Remote editing needs a server snapshot and revision check.")
                        }
                        if field.id != "description" {
                            Text("The server doesn’t expose the current value. A change replaces this setting only.")
                                .foregroundStyle(.secondary)
                        }
                        if field.options.isEmpty {
                            TextField(field.multiple ? "Comma-separated values" : "New value", text: value, axis: .vertical)
                                .lineLimit(2...7).textFieldStyle(.roundedBorder)
                        } else {
                            Picker("New value", selection: value) {
                                Text("Choose…").tag("")
                                ForEach(field.options, id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ")).tag($0) }
                            }
                        }
                        Text(field.hint).font(.callout).foregroundStyle(.secondary)
                        if let text = edit.drafts[field], field.encoded(text) == nil {
                            Text("Check the format and the 8,000-character limit.").foregroundStyle(.red)
                        }
                        HStack {
                            if field.id != "instructions" { Button("Restore default…") { reset = true } }
                            Spacer()
                            Button("Save…") { reset = false }
                                .disabled(edit.drafts[field].flatMap(field.encoded) == nil).botlineButton(.primary, loading: edit.saving)
                        }
                    }.disabled(!session.canWrite || session.binding?.certificate != nil || edit.saving)
                    if let result = edit.result { Text(result) }
                    if let problem = edit.problem { ProblemView(problem: problem) }
                    Section("Server capabilities") {
                        Text("Visibility is read-only here. Public bots appear in the directory. Private bots require an exact address. Supported servers exclude internal bots from both.")
                        Text("Model options require a readable settings map to avoid overwriting other entries.")
                        if session.binding?.certificate == nil && session.owned == nil && session.route == .external {
                            Button("Preview a local PNG…") { chooseImage() }
                        }
                        Picker("Preview icon", selection: $animation) {
                            Text("Still").tag(AvatarStyle?.none)
                            ForEach(AvatarStyle.allCases, id: \.self) { style in
                                Text(style.rawValue.capitalized).tag(Optional(style))
                            }
                        }
                        if let imageProblem { ProblemView(problem: imageProblem) }
                        Text("Preview only. This build can’t save icons or load still images from another server.").font(.caption)
                    }.foregroundStyle(.secondary)
                }.formStyle(.grouped)
            }
        }
            .onChange(of: field) { _, _ in edit.result = nil; edit.problem = nil }
            .confirmationDialog("Change \(field.label)?", isPresented: Binding(get: { reset != nil }, set: { if !$0 { reset = nil } }), presenting: reset) { restore in
                Button(restore ? "Restore default" : "Save on server") { Task { await edit.save(session, reset: restore) } }
            } message: { _ in
                Text("This changes \(edit.bot.friendlyName) on \(session.location). Access changes affect what this bot may do. A profile change can replace the conversation.")
            }
    }
}
