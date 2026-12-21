import Foundation
import ImageIO
import Darwin

enum StillIcon {
    static func load(_ location: URL) -> CGImage? {
        guard location.isFileURL, (location.host ?? "").isEmpty else { return nil }
        // iOS only previews a user-selected file. There is no remote path input.
        let path = location.path.hasPrefix("/var/") ? "/private" + location.path : location.path
        let fd = open(path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              (1...262_144).contains(info.st_size),
              let data = try? file.read(upToCount: 262_145), data.count == info.st_size,
              !data.contains(Data("acTL".utf8)),
              data.starts(with: [137,80,78,71,13,10,26,10]),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) == 1, CGImageSourceGetStatus(source) == .statusComplete,
              let type = CGImageSourceGetType(source) as String?, type == "public.png",
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, (1...512).contains(width),
              let height = properties[kCGImagePropertyPixelHeight] as? Int, (1...512).contains(height),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 128
              ] as CFDictionary) else { return nil }
        return image
    }
}


// Only bundled motion presets are renderable. A local preference stays separate
// from any future authenticated SDK avatar, and never supplies contact identity.
enum BotMotion: String, CaseIterable {
    case orbit, blink, bounce

    static func active(_ value: String?, live: Bool, reduced: Bool) -> Self? {
        guard live, !reduced, let value else { return nil }
        return Self(rawValue: value)
    }
}
