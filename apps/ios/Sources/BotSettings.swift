import SwiftUI
import BotlineUI
import UniformTypeIdentifiers
import BotdClient

struct BotBadge: View {
    let icon: String?
    let live: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric private var size = 24.0

    var body: some View {
        Group {
            if let motion = BotMotion.active(icon, live: live, reduced: reduceMotion) {
                TimelineView(.animation(minimumInterval: 1 / 24)) { tick in
                    let phase = tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4)
                    ZStack {
                        RoundedRectangle(cornerRadius: size * 0.24).fill(Color.accentColor)
                            .frame(height: size * 0.74)
                        HStack(spacing: size * 0.17) {
                            ForEach(0..<2) { _ in Capsule().fill(.white).frame(width: size * 0.14, height: size * 0.29) }
                        }
                        .scaleEffect(y: motion == .blink && phase > 3.8 ? 0.2 : 1)

                        if motion == .orbit {
                            Circle().fill(.orange).frame(width: size * 0.2)
                                .offset(x: cos(phase * .pi) * size * 0.49, y: sin(phase * .pi) * size * 0.38)
                        }
                    }.offset(y: motion == .bounce ? size * (0.10 - abs(sin(phase * .pi)) * 0.20) : 0)
                }
            } else {
                Image("BotFace").resizable().foregroundStyle(Color.accentColor)
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct BotSettings: View {
    let host: Host
    let bot: SavedBot
    let selection: DirectoryContact
    let canPreview: Bool
    let client: Client?
    @Binding var serverAvatar: BotdClient.BotSettings.Avatar?
    @Environment(Directory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    private var icon: String? {
        let choice = directory.hosts.first { $0.id == host.id }?.contacts.first { $0.key == bot.key }?.localIcon
        if choice == "buddy" { return "blink" }
        if choice == "still" { return "still" }
        return choice.flatMap { BotMotion(rawValue: $0)?.rawValue }
    }
    @State private var importing = false
    @State private var preview: CGImage?
    @State private var query = ""
    @State private var problem: Issue?
    @State private var drafts: [BotField: String] = [:]
    @State private var form: BotdClient.BotSettings?
    @FocusState private var typingDescription: Bool
    @State private var descriptionText = ""
    @State private var inheritDescription = true
    @State private var avatar: String?
    @State private var busy = false
    @State private var saved = false
    @State private var legacy = false
    @State private var issue: Issue?
    @State private var review = false
    @State private var discard = false

    private var changedDescription: Bool {
        form != nil && (inheritDescription ? nil : descriptionText) != form?.description
    }
    private var changedAvatar: Bool { form != nil && avatar != form?.avatar?.value }
    private var dirty: Bool { changedDescription || changedAvatar }
    private var invalid: Bool {
        changedDescription && !inheritDescription && BotField.description.encoded(descriptionText) == nil
    }

    private func verified() async throws -> Client {
        guard let client, selection.key == bot.key, host.credentials.fingerprint == bot.key.fingerprint,
              case .connected(let hello) = await client.status,
              host.accepts(hello), hello.role == .operator else { throw Issue("Settings unavailable", "Reconnect as an operator to reload these settings.", "Botline.settings · A verified operator connection is required.") }
        return client
    }

    @MainActor private func refresh(preserve: Bool = false) async {
        let keepDescription = preserve && changedDescription
        let keepAvatar = preserve && changedAvatar
        busy = true
        defer { busy = false }
        do {
            let fresh = try await verified().readBotSettings(bot: bot.id)
            if !keepDescription {
                descriptionText = fresh.description ?? ""
                inheritDescription = fresh.description == nil
            }
            if !keepAvatar { avatar = fresh.avatar?.value }
            form = fresh
            serverAvatar = fresh.avatar
            review = keepDescription || keepAvatar
            issue = nil
        } catch let error as BotdError where error.code.rawValue == "unknown_method" && form == nil {
            legacy = true
            issue = nil
        } catch { issue = .describe(error) }
    }

    @MainActor private func savePresentation() async {
        guard let form, !busy, issue == nil, dirty, !invalid else { return }
        var edits: [BotSettingEdit] = []
        if changedDescription {
            edits.append(inheritDescription ? .clearDescription : .setDescription(descriptionText))
        }
        if changedAvatar {
            guard let control = form.avatar else { return }
            if let avatar {
                guard let choice = control.choices.first(where: { $0.rawValue == avatar }) else { return }
                edits.append(.setAvatar(choice))
            } else { edits.append(.clearAvatar) }
        }
        guard edits.count == 1 || form.atomicDescriptionAvatar else { return }
        busy = true
        defer { busy = false }
        do {
            let connection = try await verified()
            try await connection.saveBotSettings(form, edits: edits)
            saved = true
            await refresh()
        } catch let error as BotdError where error.code.rawValue == "config_conflict" {
            issue = Issue("Settings changed", "Reload the server values to compare them with your draft.", "BotdClient.BotdError (config_conflict) · The saved revision or connection changed.")
        } catch { issue = .describe(error) }
    }

    @ViewBuilder private var serverForm: some View {
        Section("On " + host.location) {
            if let form {
                if review && dirty {
                    Text("Review your draft against the current server values.").font(.headline)
                    LabeledContent("Saved description", value: form.description ?? "Inherited")
                    LabeledContent("Saved animation", value: form.avatar?.value ?? "Default")
                }
                BotlineField("Description", error: invalid ? "Shorten the description or remove unsupported characters." : nil, focused: typingDescription) {
                    TextField("Description", text: Binding(get: { descriptionText }, set: {
                        descriptionText = $0
                        inheritDescription = false
                    }), axis: .vertical)
                    .lineLimit(1...6).focused($typingDescription).accessibilityIdentifier("server-description")
                }
                if !inheritDescription {
                    Button("Use inherited description") { inheritDescription = true; descriptionText = "" }
                } else { Text("Using inherited description").foregroundStyle(.secondary) }
                if let control = form.avatar {
                    Picker("Bot animation", selection: $avatar) {
                        Text("Default").tag(String?.none)
                        ForEach(control.choices, id: \.rawValue) { item in
                            Text(item.rawValue.capitalized).tag(Optional(item.rawValue))
                        }
                        if let avatar, !control.choices.contains(where: { $0.rawValue == avatar }) {
                            Text("Other animation").tag(Optional(avatar))
                        }
                    }.accessibilityIdentifier("server-avatar")
                }
                let unsupported = (changedAvatar && changedDescription && !form.atomicDescriptionAvatar)
                    || (changedAvatar && (form.avatar == nil || (avatar != nil && form.avatar?.choices.contains(where: { $0.rawValue == avatar }) != true)))
                if unsupported { Text("The server can’t save this combination. Revert one change to continue.") }
                Button("Save changes") {
                    typingDescription = false
                    Task { await savePresentation() }
                }
                .botlineButton(.primary, loading: busy)
                .disabled(!dirty || invalid || unsupported || issue != nil || client == nil)
                if dirty { Text("Unsaved changes").foregroundStyle(.secondary) }
                else if saved { Label("Saved on server", systemImage: "checkmark.circle") }
            }
            if busy { ProgressView("Checking settings…") }
            if let issue {
                ProblemView(issue: issue, action: "Reload settings") { Task { await refresh(preserve: true) } }
            } else if client == nil {
                ProblemView(issue: .stale)
            }
        }.disabled(busy)
    }



    var body: some View {
        NavigationStack {
            List {
                if !canPreview && form != nil {
                    Text("Editing paused. Your draft is still here. Reconnect as an operator to continue.")
                }
                if canPreview && !legacy && (query.isEmpty || "description animation avatar".localizedCaseInsensitiveContains(query) || dirty) {
                    serverForm
                }
                if query.isEmpty {
                    Section {
                        HStack {
                            BotBadge(icon: icon ?? (form?.avatar == nil ? selection.avatar?.rawValue : form?.avatar?.value), live: client != nil)
                            VStack(alignment: .leading) {
                                Text(bot.alias.botDisplayName).font(.headline)
                                Text(host.location).foregroundStyle(.secondary)
                            }
                        }
                        Picker("Icon on this device", selection: Binding(get: { icon ?? "server" }, set: { choice in
                            do { try directory.setIcon(choice, for: bot.key, on: host); problem = nil }
                            catch { problem = .describe(error) }
                        })) {
                            Text("From server").tag("server")
                            Text("Botline").tag("still")
                            ForEach(BotMotion.allCases, id: \.rawValue) { Text($0.rawValue.capitalized).tag($0.rawValue) }
                        }
                        .accessibilityIdentifier("local-icon")
                        .accessibilityValue(icon == "still" ? "Botline" : icon?.capitalized ?? "From server")
                        Button { importing = true } label: {
                            Label("Preview a still image", systemImage: "photo")
                        }
                        if let preview {
                            HStack {
                                Image(decorative: preview, scale: 1).resizable().scaledToFill()
                                    .frame(width: 54, height: 54).clipShape(Circle())
                                Text("Preview only. This image won’t be saved or uploaded.").font(.footnote)
                            }
                        }
                        if let problem { ProblemView(issue: problem) }
                    } footer: { Text("Only this device uses the icon. Animation stops offline and with Reduce Motion.") }
                }
                if canPreview {
                    if query.isEmpty {
                        Section {
                            Label("Settings preview", systemImage: "eye")
                                .font(.headline)
                            Text(legacy ? "This server doesn’t support saving bot settings. Drafts stay on this device." : "The fields below are local previews. They don’t change the server.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    group("General", legacy ? BotField.common : BotField.common.filter { $0 != .description })
                    group("Advanced · Access", BotField.access)
                } else {
                    Section("Read only") {
                        Text(selection.address).textSelection(.enabled)
                        Text("Only an authorized operator can change server settings.").foregroundStyle(.secondary)
                    }
                }
                if query.isEmpty || "identity visibility public private internal model options".localizedCaseInsensitiveContains(query) {
                    Section("Server capabilities") {
                        LabeledContent("Visibility", value: "Unknown")
                        Text("The directory doesn’t return this bot’s visibility setting. Public bots appear in the authenticated directory. Private bots require the exact address. Neither grants messaging access. Internal bots stay out of listings and exact lookups. People can’t message them.")
                        if canPreview {
                            Text("Only individually approved local bots with a matching messaging grant can contact an internal bot.")
                            Text("Model options are hidden to protect existing entries. The server doesn’t provide a readable list.")
                        }
                        LabeledContent("Bot ID", value: bot.id.rawValue).textSelection(.enabled)
                    }.font(.footnote).foregroundStyle(.secondary)
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.png]) { result in
                Task {
                    let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                        guard let url = try? result.get() else { return nil }
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        return StillIcon.load(url)
                    }.value
                    preview = image
                    problem = image == nil ? Issue("Image unavailable", "Choose a still PNG up to 256 KB and 512 pixels per side.", "Botline.icon · The file could not be opened or validated.") : nil
                }
            }
            .navigationTitle("Bot settings")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Search settings")
            .task { if canPreview && form == nil && !legacy { await refresh() } }
            .toolbar { Button("Done") { if dirty { discard = true } else { dismiss() } }.disabled(busy) }
            .interactiveDismissDisabled(dirty || busy)
            .confirmationDialog("Discard your changes?", isPresented: $discard) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
        }
    }

    @ViewBuilder private func group(_ title: String, _ fields: [BotField]) -> some View {
        Section(title) {
            ForEach(fields.filter { query.isEmpty || ($0.label + " " + $0.id).localizedCaseInsensitiveContains(query) }) { field in
                NavigationLink {
                    FieldEditor(field: field, value: Binding(get: {
                        drafts[field] ?? ""
                    }, set: { drafts[field] = $0 }), edited: drafts[field] != nil)
                } label: {
                    LabeledContent(field.label, value: drafts[field] == nil ? "" : "Draft")
                }
                .accessibilityIdentifier("field-" + field.id)
            }
        }
    }

}

// Other settings are local previews only.
private struct FieldEditor: View {
    let field: BotField
    @Binding var value: String
    let edited: Bool
    @State private var touched = false

    var body: some View {
        Form {
            Section {
                Label("Preview only", systemImage: "eye").font(.headline)
                Text("This draft stays on this device until you close Bot settings. It doesn’t show or change the current value.").foregroundStyle(.secondary)
                if field.options.isEmpty {
                    TextField(field.multiple ? "Comma-separated values" : "New value", text: $value, axis: .vertical)
                        .lineLimit(2...10).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("setting-value")
                } else {
                    Picker("New value", selection: $value) {
                        Text("Choose…").tag("")
                        ForEach(field.options, id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ")).tag($0) }
                    }
                }
                if (edited || touched) && field.encoded(value) == nil { ProblemView(issue: .invalidSetting) }
            } footer: { Text(field.hint.hasPrefix("Default") ? field.hint : field.hint + "\nDefault · " + field.fallback) }
        }
        .onChange(of: value) { touched = true }
        .navigationTitle(field.label)
    }
}
