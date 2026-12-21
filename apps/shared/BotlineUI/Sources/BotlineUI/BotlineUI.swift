import SwiftUI

public enum BotlineTheme {
    static func solidChrome(reduceTransparency: Bool, contrast: ColorSchemeContrast) -> Bool {
        reduceTransparency || contrast == .increased
    }

    public static let small: CGFloat = 4
    public static let related: CGFloat = 8
    public static let gap: CGFloat = 12
    public static let inset: CGFloat = 16
    public static let radius: CGFloat = 12
    public static let composerRadius: CGFloat = 20
    public static let readingWidth: CGFloat = 640
    public static let ink = Color.primary
    public static let muted = Color.secondary
    public static let focus = Color.accentColor
    public static let error = Color.red
    #if os(macOS)
    public static let line = Color(nsColor: .separatorColor)
    public static let surface = Color(nsColor: .controlBackgroundColor)
    public static let target: CGFloat = 32
    #else
    public static let line = Color(uiColor: .separator)
    public static let surface = Color(uiColor: .secondarySystemBackground)
    public static let target: CGFloat = 44
    #endif
}

public struct BotlineButtonStyle: ButtonStyle {
    public enum Kind { case primary, quiet, icon, primaryIcon }
    private let kind: Kind
    fileprivate let loading: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    public init(_ kind: Kind) { self.kind = kind; loading = false }
    fileprivate init(_ kind: Kind, loading: Bool) { self.kind = kind; self.loading = loading }

    public func makeBody(configuration: Configuration) -> some View {
        let primary = kind == .primary || kind == .primaryIcon
        let icon = kind == .icon || kind == .primaryIcon
        let shape = RoundedRectangle(cornerRadius: icon ? 100 : BotlineTheme.radius, style: .continuous)
        let fill = primary && enabled ? BotlineTheme.ink : BotlineTheme.ink.opacity(primary ? 0.09 : 0.055)
        let text = !enabled ? BotlineTheme.muted : primary ? (scheme == .dark ? Color.black : Color.white) : BotlineTheme.ink
        ZStack {
            configuration.label.opacity(loading ? 0 : 1)
            if loading { ProgressView().controlSize(.small).accessibilityHidden(true) }
        }
            .font(.body.weight(.semibold))
            .foregroundStyle(text)
            .padding(.horizontal, icon ? 0 : BotlineTheme.gap)
            .frame(minWidth: BotlineTheme.target, minHeight: BotlineTheme.target)
            .background(fill, in: shape)
            .overlay(shape.fill(Color.gray.opacity(enabled && configuration.isPressed ? 0.28 : 0)).allowsHitTesting(false))
            .overlay(shape.stroke(focused ? BotlineTheme.focus : contrast == .increased ? BotlineTheme.ink : .clear,
                                  lineWidth: focused ? 2 : 1).allowsHitTesting(false))
            .contentShape(shape)
            .modifier(ControlFeedback(shape: shape, enabled: enabled, pressed: configuration.isPressed))
    }
}

private struct ControlFeedback: ViewModifier {
    let shape: RoundedRectangle
    let enabled: Bool
    let pressed: Bool
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            #if os(macOS)
            .onHover { hovering = $0 }
            .overlay(shape.stroke(Color.primary.opacity(enabled && hovering ? 0.24 : 0)).allowsHitTesting(false))
            .shadow(color: .black.opacity(enabled && hovering && !pressed ? 0.09 : 0), radius: 3, y: 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovering)
            #endif
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: pressed)
    }
}

public struct BotlineContactRow<Avatar: View>: View {
    private let title: String
    private let subtitle: String?
    private let selected: Bool
    private let avatar: Avatar
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate

    public init(title: String, subtitle: String? = nil, selected: Bool = false, @ViewBuilder avatar: () -> Avatar) {
        self.title = title
        self.subtitle = subtitle
        self.selected = selected
        self.avatar = avatar()
    }

    public var body: some View {
        HStack(spacing: BotlineTheme.gap) {
            avatar.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: BotlineTheme.small) {
                Text(verbatim: title).font(.headline.weight(selected ? .bold : .semibold))
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle).font(.callout).foregroundStyle(.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if selected && differentiate { Image(systemName: "checkmark").accessibilityHidden(true) }
        }
        .frame(minHeight: 46).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

public struct BotlineField<Control: View>: View {
    private let label: LocalizedStringKey
    private let helper: String?
    private let error: String?
    private let control: Control
    private let externalFocus: Bool?
    @FocusState private var focused: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    public init(_ label: LocalizedStringKey, helper: String? = nil, error: String? = nil, focused: Bool? = nil,
                @ViewBuilder control: () -> Control) {
        self.label = label
        self.helper = helper
        self.error = error
        self.control = control()
        externalFocus = focused
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: BotlineTheme.radius, style: .continuous)
        VStack(alignment: .leading, spacing: BotlineTheme.small) {
            Text(label).font(.subheadline.weight(.semibold)).accessibilityHidden(true)
            Group {
                if externalFocus != nil { control }
                else { control.focused($focused) }
            }.labelsHidden().textFieldStyle(.plain)
                .accessibilityLabel(Text(label))
                .accessibilityHint(Text(verbatim: error ?? helper ?? ""))
                .padding(.horizontal, BotlineTheme.gap).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: BotlineTheme.target, alignment: .leading)
                .background(BotlineTheme.surface, in: shape)
                .overlay(shape.stroke(error != nil ? BotlineTheme.error : (externalFocus ?? focused) ? BotlineTheme.focus :
                    contrast == .increased ? BotlineTheme.ink : BotlineTheme.line, lineWidth: (externalFocus ?? focused) || error != nil ? 2 : 1)
                    .allowsHitTesting(false))
                .overlay {
                    if error != nil && (externalFocus ?? focused) {
                        shape.inset(by: -3).stroke(BotlineTheme.focus, lineWidth: 1.5).allowsHitTesting(false)
                    }
                }
            if let error {
                Label {
                    Text(verbatim: error)
                } icon: {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(BotlineTheme.error)
                }.font(.body).foregroundStyle(.primary)
            } else if let helper {
                Text(verbatim: helper).font(.callout).foregroundStyle(.secondary)
            }
        }.fixedSize(horizontal: false, vertical: true)
    }
}

private struct Composer: ViewModifier {
    let focused: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: BotlineTheme.composerRadius, style: .continuous)
        content
            #if os(macOS)
            .padding(BotlineTheme.related).padding(.leading, BotlineTheme.small)
            #else
            .padding(BotlineTheme.small)
            #endif
            .background {
                if BotlineTheme.solidChrome(reduceTransparency: opaque, contrast: contrast) {
                    shape.fill(BotlineTheme.surface)
                } else {
                    #if compiler(>=6.2)
                    if #available(macOS 26, iOS 26, *) {
                        Color.clear.glassEffect(.regular, in: shape)
                    } else {
                        shape.fill(.regularMaterial)
                    }
                    #else
                    shape.fill(.regularMaterial)
                    #endif
                }
            }
            .overlay(shape.stroke(focused ? BotlineTheme.focus : contrast == .increased ? BotlineTheme.ink : BotlineTheme.line,
                                  lineWidth: focused ? 2 : 1).allowsHitTesting(false))
    }
}

private struct LoadingAction: ViewModifier {
    let kind: BotlineButtonStyle.Kind
    let loading: Bool
    func body(content: Content) -> some View {
        content.buttonStyle(BotlineButtonStyle(kind, loading: loading))
            .disabled(loading)
            .accessibilityValue(loading ? Text("In progress") : Text(""))
    }
}

public extension View {
    func botlineButton(_ kind: BotlineButtonStyle.Kind, loading: Bool = false) -> some View {
        modifier(LoadingAction(kind: kind, loading: loading))
    }

    func botlineComposer(focused: Bool = false) -> some View { modifier(Composer(focused: focused)) }

    func botlinePanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: BotlineTheme.radius, style: .continuous)
        return padding(BotlineTheme.gap).background(BotlineTheme.surface, in: shape)
            .overlay(shape.stroke(BotlineTheme.line).allowsHitTesting(false))
    }
}
