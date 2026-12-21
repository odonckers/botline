# BotlineUI

One SwiftPM product for macOS 14+ and iOS 17+. From either app use the local package at `../shared/BotlineUI` and `import BotlineUI`. There are no external dependencies or app models.

```swift
BotlineContactRow(title: "Chief", subtitle: "Read only", selected: selected) {
    Image(systemName: "person")
}
BotlineField("Server", helper: "Use a host and port.", error: issue, focused: editing) {
    TextField("nas.example.com:7443", text: $server).focused($editing)
}
Button("Save", action: save).botlineButton(.primary, loading: saving)
Button("Cancel", action: cancel).buttonStyle(BotlineButtonStyle(.quiet))
```

- Use `.icon` for quiet symbols and `.primaryIcon` for a single prominent action. Give symbol-only controls an accessible name. The loading modifier disables the real button and reserves its label size. Keep permission checks and other disabled conditions on the control.
- List or NavigationLink owns selection. Provide a friendly name and a single authorized preview. Keep independent actions such as Save contact outside the combined row.
- Apply `.botlineComposer(focused:)` to the controls around the input. It uses opaque surfaces with Reduce Transparency or increased contrast. On earlier OS versions it uses regular material. Apply `.botlinePanel()` to content such as a recoverable error. Keep native Menu and inspector presentation.
- A field wraps one native control. Supply `focused:` when the app already binds its own focus. Pass only sanitized error and helper text. The owner manages recovery, accessibility names on additional actions and sensitive diagnostics.
- BotlineTheme defines 4, 8, 12 and 16 point spacing, a 12 point panel radius, a 20 point composer radius and platform target sizes. Use Apple semantic font styles and colors. Mac hover and press transitions respect Reduce Motion.

Run `swift test` in this directory on macOS. Tests cover composition, target size during loading, the narrow contact and error field layout, and the opaque chrome decision. They do not run VoiceOver or change system preferences.
