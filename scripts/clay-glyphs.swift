// Cuts Clay's four menu bar glyphs (spring, summer, fall, winter) out of the large top row of mole-menubar-preview.png and
// makes them template images: black, with the ink as opacity, so macOS colors them for light and dark menu bars.
// swift scripts/clay-glyphs.swift Assets/Clay/sheets/mole-menubar-preview.png Assets/Clay/menubar
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3, let source = NSImage(contentsOfFile: arguments[1])?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("swift scripts/clay-glyphs.swift SHEET OUTPUT_FOLDER"); exit(1)
}
let width = source.width, height = source.height
var pixels = [UInt8](repeating: 0, count: width * height * 4)
let space = CGColorSpaceCreateDeviceRGB()
let reader = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
reader.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
// Rows from the top: the large glyphs stand above the light and dark strips, which begin near 52% of the height.
let top = 0, bottom = Int(Double(height) * 0.5)
func ink(_ x: Int, _ y: Int) -> Double {
    let i = (y * width + x) * 4
    let luminance = (0.299 * Double(pixels[i]) + 0.587 * Double(pixels[i + 1]) + 0.114 * Double(pixels[i + 2])) / 255
    // The sheet's background is a light gray (0.95); the ink is near black.
    return min(max((0.93 - luminance) / 0.8, 0), 1)
}
// Columns with ink, split where a run of empty columns is wide enough.
var columns: [Bool] = (0..<width).map { x in (top..<bottom).contains { ink(x, $0) > 0.3 } }
var runs: [(Int, Int)] = []
var x = 0
while x < width {
    guard columns[x] else { x += 1; continue }
    var end = x
    var gap = 0
    var probe = x
    while probe < width, gap < 25 { if columns[probe] { end = probe; gap = 0 } else { gap += 1 }; probe += 1 }
    runs.append((x, end))
    x = probe
}
let names = ["spring", "summer", "fall", "winter"]
guard runs.count == names.count else { print("found \(runs.count) glyphs, not 4: \(runs)"); exit(1) }
try? FileManager.default.createDirectory(atPath: arguments[2], withIntermediateDirectories: true)
for (name, run) in zip(names, runs) {
    let rows = (top..<bottom).filter { y in (run.0...run.1).contains { ink($0, y) > 0.3 } }
    let box = CGRect(x: run.0, y: rows.first!, width: run.1 - run.0 + 1, height: rows.last! - rows.first! + 1)
    // Every glyph the same height in the menu bar, as macOS's own: 18 points, and twice that for Retina.
    for scale in [1, 2] {
        let outHeight = 18 * scale
        let outWidth = Int((Double(box.width) / Double(box.height) * Double(outHeight)).rounded(.up))
        var mask = [UInt8](repeating: 0, count: Int(box.width) * Int(box.height))
        for y in 0..<Int(box.height) { for x in 0..<Int(box.width) { mask[y * Int(box.width) + x] = UInt8(ink(Int(box.minX) + x, Int(box.minY) + y) * 255) } }
        let maskImage = CGImage(width: Int(box.width), height: Int(box.height), bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: Int(box.width),
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                provider: CGDataProvider(data: Data(mask) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        let out = CGContext(data: nil, width: outWidth, height: outHeight, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        out.interpolationQuality = .high
        let rect = CGRect(x: 0, y: 0, width: outWidth, height: outHeight)
        out.clip(to: rect, mask: maskImage)
        out.setFillColor(.black)
        out.fill(rect)
        let rep = NSBitmapImageRep(cgImage: out.makeImage()!)
        let file = "\(arguments[2])/\(name)\(scale == 2 ? "@2x" : "").png"
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
        print(file, outWidth, "x", outHeight)
    }
}
