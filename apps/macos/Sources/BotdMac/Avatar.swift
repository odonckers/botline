import SwiftUI
import ImageIO
import Darwin

enum AvatarStyle: String, CaseIterable {
    case orbit, blink, bounce

    static func motion(_ id: String?, online: Bool, reduced: Bool) -> Self? {
        guard online, !reduced, let id else { return nil }
        return Self(rawValue: id)
    }
}

struct BotFace: View {
    var style: AvatarStyle? = nil
    var online = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let motion = AvatarStyle.motion(style?.rawValue, online: online, reduced: reduced)
        TimelineView(.animation(minimumInterval: 1 / 24, paused: motion == nil)) { tick in
            let t = tick.date.timeIntervalSinceReferenceDate
            let blink = motion == .blink && t.truncatingRemainder(dividingBy: 3) < 0.16
            RoundedRectangle(cornerRadius: 7).fill(style == .blink ? Color.teal : style == .bounce ? Color.indigo : Color.blue).frame(width: 29, height: 24)
                .overlay(alignment: .bottom) {
                    HStack(alignment: .bottom, spacing: 4) {
                        Rectangle().frame(width: 6, height: blink ? 3 : 10)
                        Rectangle().frame(width: 6, height: 4)
                    }.foregroundStyle(.white).padding(.bottom, 9)
                }
                .offset(y: motion == .bounce ? 3 - 7 * abs(sin(t * 3)) : 0)
                .overlay {
                    if motion == .orbit {
                        Circle().fill(.orange).frame(width: 6, height: 6)
                            .offset(x: 16 * cos(t * 2), y: 13 * sin(t * 2))
                    }
                }
        }.frame(width: 38, height: 34).accessibilityHidden(true)
    }
}

enum StillIcon {
    static var localDirectory: URL {
        let config = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].flatMap { $0.hasPrefix("/") ? $0 : nil }
        return URL(fileURLWithPath: config ?? NSHomeDirectory() + "/.config").appendingPathComponent("botd/avatars")
    }

    static func load(_ url: URL, in directory: URL) -> NSImage? {
        guard url.isFileURL, directory.isFileURL, url.host == nil || url.host == "",
              url.deletingLastPathComponent().path == directory.path,
              url.lastPathComponent.range(of: #"\A[a-z0-9-]{1,64}\.png\z"#, options: .regularExpression) != nil
        else { return nil }
        let dir = open(directory.path, O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard dir >= 0 else { return nil }
        defer { close(dir) }
        let fd = openat(dir, url.lastPathComponent, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        let limit = 256 * 1024
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= limit,
              let data = try? file.read(upToCount: limit + 1), data.count <= limit,
              data.starts(with: [137,80,78,71,13,10,26,10]),
              !data.contains(Data("acTL".utf8)),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) == 1, CGImageSourceGetStatus(source) == .statusComplete,
              CGImageSourceGetType(source) as String? == "public.png",
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, (1...512).contains(width),
              let height = properties[kCGImagePropertyPixelHeight] as? Int, (1...512).contains(height),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 128
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }
}
