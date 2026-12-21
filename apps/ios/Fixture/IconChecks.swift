import Foundation
import ImageIO

@main struct IconChecks {
    static func main() throws {
        let file = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        func sample(_ width: Int, _ type: String, frames: Int = 1) throws {
            let context = CGContext(data: nil, width: width, height: 16, bitsPerComponent: 8,
                                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            let data = NSMutableData()
            let output = CGImageDestinationCreateWithData(data, type as CFString, frames, nil)!
            for _ in 0..<frames { CGImageDestinationAddImage(output, context.makeImage()!, nil) }
            precondition(CGImageDestinationFinalize(output))
            try (data as Data).write(to: file)
        }
        do {
            let type = "public.png"
            try sample(256, type)
            precondition(StillIcon.load(file)?.width == 128)
            let link = file.appendingPathExtension("png")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
            defer { try? FileManager.default.removeItem(at: link) }
            precondition(StillIcon.load(link) == nil)
            try sample(513, type)
            precondition(StillIcon.load(file) == nil)
        }
        try sample(256, "public.jpeg")
        precondition(StillIcon.load(file) == nil)
        try sample(48, "public.png", frames: 2)
        precondition(StillIcon.load(file) == nil)
        try Data("<svg/>".utf8).write(to: file)
        precondition(StillIcon.load(file) == nil)
        try Data(count: 262_145).write(to: file)
        precondition(StillIcon.load(file) == nil)
        precondition(StillIcon.load(URL(string: "https://invalid.example/icon.jpg")!) == nil)
        for value in ["orbit", "blink", "bounce"] {
            precondition(BotMotion.active(value, live: true, reduced: false)?.rawValue == value)
            precondition(BotMotion.active(value, live: true, reduced: true) == nil)
            precondition(BotMotion.active(value, live: false, reduced: false) == nil)
        }
        precondition(BotMotion.active(nil, live: true, reduced: false) == nil)
        precondition(BotMotion.active("unknown", live: true, reduced: false) == nil)
        print("PNG thumbnail, animated PNG, JPEG, dimensions, bytes, SVG and URL checks passed. Three motions and still fallbacks passed.")
    }
}
