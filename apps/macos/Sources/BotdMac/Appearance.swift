import BotlineUI
import SwiftUI

struct MessageLine: View {
    let author: String
    let text: String
    let outgoing: Bool
    let compact: Bool
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 15
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HStack(spacing: 0) {
            if outgoing { Spacer(minLength: compact ? 36 : 80) }
            Text(verbatim: text)
                .font(.system(size: compact ? size * 0.94 : size))
                .lineSpacing(compact ? 3 : 5)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(outgoing ? BotlineTheme.onSolid(in: scheme) : BotlineTheme.ink)
                .padding(.horizontal, outgoing ? BotlineTheme.inset : 0)
                .padding(.vertical, outgoing ? 9 : 0)
                .background {
                    if outgoing {
                        shape.fill(BotlineTheme.solid(in: scheme))
                            .overlay(shape.stroke(.primary.opacity(contrast == .increased ? 1 : 0)))
                    }
                }
                .accessibilityLabel(author + ", " + text)
            if !outgoing { Spacer(minLength: 0) }
        }
    }
}
