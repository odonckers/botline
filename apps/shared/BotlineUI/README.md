<a id="botlineui"></a>

# Oxi shared Swift UI

Run the layout and interaction checks on macOS from `apps/shared/BotlineUI`.

```sh
swift test
```

Expect passing checks for composition, button size while loading, narrow contact rows, field errors and strong outlines. These tests do not run VoiceOver or change system preferences.

## Use the package

The Swift apps target macOS 14 and iOS 17 or later. Both reference the local SwiftPM product `BotlineUI` at `../shared/BotlineUI`. It has no external dependencies or app models. In a SwiftUI view, use `import BotlineUI`.

- Style a button with `.botlineButton(.primary, loading: saving)`. Use `.icon` for quiet symbols and `.primaryIcon` for a single prominent action. Give symbol-only controls an accessible name. The loading modifier disables the real button and reserves its label size. Keep permission checks and other disabled conditions on the control.
- Let `List` or `NavigationLink` own selection for `BotlineContactRow`. Provide a friendly name and a single authorized preview. Keep independent actions such as Save contact outside the combined row.
- Apply `.botlineComposer(focused:)` to the controls around the input. The surface is opaque. Reduce Transparency and increased contrast strengthen its outline. Apply `.botlinePanel()` to content such as a recoverable error. Keep native Menu and inspector presentation.
- `BotlineField` wraps one native control. Supply `focused:` when the app already binds its own focus. Pass only sanitized error and helper text. The owner manages recovery, accessibility names on additional actions and sensitive diagnostics.
- `BotlineTheme` defines 4, 8, 12 and 16 point spacing, a 12 point panel radius, a 20 point composer radius and platform target sizes. Use Apple semantic font styles and colors. Mac hover and press transitions respect Reduce Motion.
