import AppKit

@MainActor
enum RelayMark {
    static let menu = template("template", points: 18)
    static let welcome = template("black", points: 32)

    // Both pixel densities share the same point size. AppKit chooses the
    // representation for the current screen and supplies the menu-bar tint.
    private static func template(_ name: String, points: Int) -> NSImage {
        let size = NSSize(width: CGFloat(points), height: CGFloat(points))
        let image = NSImage(size: size)
        for scale in [1, 2] {
            let resource = "Botline-\(name)-\(points * scale)"
            guard let url = Bundle.module.url(forResource: resource, withExtension: "png", subdirectory: "Relay"),
                  let data = try? Data(contentsOf: url),
                  let rep = NSBitmapImageRep(data: data) else { continue }
            rep.size = size
            image.addRepresentation(rep)
        }
        if image.representations.isEmpty,
           let fallback = NSImage(systemSymbolName: "bubble.left", accessibilityDescription: nil) {
            fallback.isTemplate = true
            return fallback
        }
        image.isTemplate = true
        return image
    }
}
