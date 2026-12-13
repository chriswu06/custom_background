import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A clipboard of its own, so that the demo leaves the real one alone.
public final class DemoClipboard: ClipboardBoard {
    public var access = ClipboardAccess.allowed
    public private(set) var changeCount = 0
    private var content = ClipboardContent(parts: [])

    public init() {}

    public var types: [[String]] { content.parts.map { $0.formats.map(\.type) } }
    public func data(part: Int, type: String) -> Data? { content.parts[part].data(type) }

    public func write(_ content: ClipboardContent) {
        self.content = content
        changeCount += 1
    }

    public func ask() {}

    // MARK: Examples

    /// Made-up things, as if they had been copied during the last two days.
    public static func fill(_ disk: ClipboardDisk, now: Date) async {
        for (minutes, app, content) in examples {
            let capture = ClipboardCapture(content)
            _ = await disk.save(ClipboardItem(
                id: UUID(), date: now.addingTimeInterval(-60 * minutes), kind: capture.kind, text: String(capture.text.prefix(ClipboardItem.textLimit)),
                length: capture.text.count, paths: capture.paths, source: ClipboardSource(bundleID: app.0, name: app.1),
                size: content.size, identity: capture.identity), content)
        }
    }

    private static let notes = ("com.apple.Notes", "Notes"), safari = ("com.apple.Safari", "Safari"), finder = ("com.apple.finder", "Finder")
    private static let preview = ("com.apple.Preview", "Preview"), textEdit = ("com.apple.TextEdit", "TextEdit")

    private static var examples: [(Double, (String, String), ClipboardContent)] {
        [(2, notes, text("Oat milk, lemons, two baguettes")),
         (9, safari, text("https://example.com/recipes/lemon-tart")),
         (26, preview, picture(width: 640, height: 420)),
         (48, textEdit, text("The ferry leaves at 9:40 from the north pier.\nBring the blue folder and the small umbrella.\nSam has the tickets.\nWe are back before dinner.")),
         (95, finder, files(["/System/Library/CoreServices/Finder.app", "/Users/Shared/no longer there.pdf"])),
         (130, textEdit, text("func greet(_ name: String) -> String {\n    \"Hello, \\(name)!\"\n}")),
         (60 * 21, finder, files(["/System/Applications/Calculator.app"])),
         (60 * 22, notes, text(String(repeating: "Planted garlic, watered the beans, talked to the neighbors’ cat. ", count: 60))),
         (60 * 27, ("com.example.draw", "Drawing"), ClipboardContent(parts: [.init(formats: [.init(type: "com.example.shape", data: Data(count: 900))])])),
         (60 * 50, safari, text("42 Harbor Street"))]
    }

    private static func text(_ text: String) -> ClipboardContent {
        ClipboardContent(parts: [.init(formats: [.init(type: "public.utf8-plain-text", data: Data(text.utf8))])])
    }

    private static func files(_ paths: [String]) -> ClipboardContent {
        ClipboardContent(parts: paths.map { .init(formats: [.init(type: "public.file-url", data: URL(filePath: $0).dataRepresentation)]) })
    }

    private static func picture(width: Int, height: Int) -> ClipboardContent {
        let data = NSMutableData()
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return text("") }
        context.setFillColor(CGColor(srgbRed: 0.98, green: 0.8, blue: 0.55, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(srgbRed: 0.95, green: 0.45, blue: 0.35, alpha: 1))
        context.fillEllipse(in: CGRect(x: Double(width) * 0.55, y: Double(height) * 0.35, width: 150, height: 150))
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.35, blue: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: Double(width), height: Double(height) * 0.4))
        if let image = context.makeImage(), let target = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(target, image, nil)
            CGImageDestinationFinalize(target)
        }
        return ClipboardContent(parts: [.init(formats: [.init(type: UTType.png.identifier, data: data as Data)])])
    }
}
