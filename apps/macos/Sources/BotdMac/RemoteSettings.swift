import BotlineUI
import SwiftUI
import BotdClient

extension Session {
    var remoteTarget: DirectoryContact? {
        guard binding?.certificate != nil, binding?.device != nil, canWrite, shellSync == .live,
              let selection else { return nil }
        return contacts.first { $0.key != nil && $0.standingThread == selection }
    }

    func inspectRemote() {
        guard let row = remoteTarget, let client, remoteEdit?.busy != true else { return }
        if let current = remoteEdit, current.bot == row.bot, current.client === client {
            showingRemote.toggle()
        } else {
            if let current = remoteEdit, !current.edits.isEmpty {
                editDrafts[current.bot] = current
            }
            remoteEdit = editDrafts.removeValue(forKey: row.bot) ?? RemoteEdit(row, client)
            remoteEdit?.needsRefresh = true
            showingRemote = true
        }
    }
}

@MainActor @Observable
final class RemoteEdit {
    let bot: Wire.BotId
    let name: String
    let client: Client
    private(set) var form: BotdClient.BotSettings?
    var text: String?
    var avatar: String?
    var busy = false
    var problem: Problem?
    var saved = false
    var review = false
    var legacy = false
    var loaded = false
    var needsRefresh = true
    init(_ row: DirectoryContact, _ client: Client) {
        self.bot = row.bot
        self.name = row.friendlyName
        self.client = client
    }
    func authorized(_ session: Session) -> Bool {
        session.remoteTarget?.bot == bot && session.client === client && session.remoteEdit === self
    }
    var edits: [BotSettingEdit] {
        guard let form else { return [] }
        var result: [BotSettingEdit] = []
        if text != form.description { result.append(text.map(BotSettingEdit.setDescription) ?? .clearDescription) }
        if let control = form.avatar, avatar != control.value {
            if let avatar {
                guard let choice = control.choices.first(where: { $0.rawValue == avatar }) else { return [] }
                result.append(.setAvatar(choice))
            } else { result.append(.clearAvatar) }
        }
        return result
    }
    var validText: Bool { text.map { BotField.description.encoded($0) != nil } ?? true }
    var valid: Bool {
        !busy && !needsRefresh && problem == nil && validText &&
            (edits.count == 1 || edits.count == 2 && form?.atomicDescriptionAvatar == true)
    }
    func load(_ session: Session, discard: Bool = false) async {
        guard !busy, authorized(session) else { return }
        busy = true
        defer { busy = false }
        do {
            let current = try await client.readBotSettings(bot: bot)
            guard authorized(session) else { return }
            let keepText = !discard && loaded && text != form?.description
            let keepIcon = !discard && loaded && avatar != form?.avatar?.value
            if !keepText { text = current.description }
            if !keepIcon { avatar = current.avatar?.value }
            review = keepText || keepIcon
            form = current
            loaded = true
            needsRefresh = false
            problem = nil
            saved = false
        } catch {
            legacy = (error as? BotdError)?.code.rawValue == "unknown_method"
            problem = Problem(legacy ? "Settings unavailable" : "Can’t read settings",
                legacy ? "Update this server to edit the bot here." : "Check your access and reload the bot’s settings.",
                "read_bot_settings", cause: error)
        }
    }
    func save(_ session: Session) async {
        guard valid, let form, authorized(session) else { return }
        let changes = edits
        let expectedText = text
        let expectedAvatar = avatar
        busy = true
        saved = false
        defer { busy = false }
        do {
            try await client.saveBotSettings(form, edits: changes)
            let result = try await client.readBotSettings(bot: bot)
            guard authorized(session), result.description == expectedText, result.avatar?.value == expectedAvatar else {
                throw BotdError("config_conflict", "Read again")
            }
            self.form = result
            review = false
            saved = true
            session.reloadDirectory()
        } catch {
            needsRefresh = true
            let conflict = (error as? BotdError)?.code.rawValue == "config_conflict"
            problem = Problem(conflict ? "Settings changed" : "Couldn’t confirm the save",
                "Reload to compare your draft with the server before saving again.", "save_bot_settings", cause: error)
        }
    }
}

struct RemoteSettings: View {
    @Bindable var edit: RemoteEdit
    let session: Session
    @State private var confirm = false
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                BotFace(style: edit.avatar.flatMap(AvatarStyle.init(rawValue:)), online: edit.authorized(session))
                Text(edit.name).font(.headline)
                Spacer()
                Button("Done") { session.showingRemote = false }.buttonStyle(BotlineButtonStyle(.quiet)).keyboardShortcut(.cancelAction)
            }.padding()
            Form {
                if !edit.authorized(session) {
                    Text("Read only. Return to this bot with operator access to continue.")
                }
                if edit.busy { ProgressView().controlSize(.small) }
                if let issue = edit.problem {
                    ProblemView(problem: issue)
                    if !edit.legacy {
                        Button("Reload and keep draft") { Task { await edit.load(session) } }
                            .disabled(edit.busy || !edit.authorized(session))
                    }
                }
                if let form = edit.form {
                    if edit.review {
                        Section("On the server") {
                            Text(form.description ?? "Default description")
                            Text("Icon · " + (form.avatar?.value ?? "Default"))
                        }
                    }
                    Group {
                        Section {
                            BotlineField("Description", helper: edit.text == nil ? "Using the server default." : nil,
                                         error: edit.validText ? nil : "Check the 8,000-character limit including formatting.") {
                                TextField("Describe this bot", text: Binding(get: { edit.text ?? "" }, set: { edit.text = $0 }), axis: .vertical)
                                    .lineLimit(2...7)
                            }
                            if edit.text != nil { Button("Use default") { edit.text = nil } }
                        }
                        if edit.edits.count > 1 && !form.atomicDescriptionAvatar {
                            Button("Revert icon") { edit.avatar = form.avatar?.value }
                            Button("Revert description") { edit.text = form.description }
                        }
                        if let control = form.avatar {
                            Picker("Icon", selection: $edit.avatar) {
                                Text("Default").tag(String?.none)
                                if let old = control.value, !control.choices.contains(where: { $0.rawValue == old }) {
                                    Text("Current icon").tag(Optional(old))
                                }
                                ForEach(control.choices, id: \.rawValue) { choice in
                                    Text(choice.rawValue.capitalized).tag(Optional(choice.rawValue))
                                }
                            }
                        }
                    }.disabled(edit.busy || !edit.authorized(session))
                    if edit.edits.count > 1 && !form.atomicDescriptionAvatar {
                        Text("This server can save only one field at a time. Revert one change to continue.")
                    }
                    HStack {
                        if edit.saved && edit.edits.isEmpty { Label("Saved", systemImage: "checkmark") }
                        Spacer()
                        Button("Save…") { confirm = true }.botlineButton(.primary, loading: edit.busy)
                            .disabled(!edit.valid || !edit.authorized(session))
                    }
                }
            }.formStyle(.grouped)
        }
        .task { if edit.needsRefresh && !edit.busy { await edit.load(session) } }
        .confirmationDialog("Save changes to \(edit.name) on \(session.location)?", isPresented: $confirm) {
            Button("Save on server") { Task { await edit.save(session) } }
        }
    }
}
