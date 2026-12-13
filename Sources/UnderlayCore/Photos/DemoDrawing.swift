import AVFoundation
import CoreGraphics

/// Draws a landscape, or a window for a screenshot, from an item's number.
struct DemoDrawing: Sendable {
    private let item: PhotoItem

    init(_ item: PhotoItem) { self.item = item }

    @concurrent
    func image(pixels: Int, shape: PhotoShape) async -> CGImage? {
        Task.isCancelled ? nil : draw(pixels: pixels, shape: shape)
    }

    private func draw(pixels: Int, shape: PhotoShape) -> CGImage? {
        let scale = Double(pixels) / Double(shape == .square ? min(item.width, item.height) : max(item.width, item.height))
        let whole = CGSize(width: Double(item.width) * scale, height: Double(item.height) * scale)
        let size = shape == .square ? CGSize(width: pixels, height: pixels) : whole
        guard let context = Self.context(size) else { return nil }
        context.translateBy(x: (size.width - whole.width) / 2, y: (size.height - whole.height) / 2)
        paint(context, size: whole, time: 0)
        return context.makeImage()
    }

    private static func context(_ size: CGSize) -> CGContext? {
        CGContext(data: nil, width: max(1, Int(size.width)), height: max(1, Int(size.height)), bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    // MARK: Painting

    /// `time` from 0 to 1 moves the sun.
    private func paint(_ context: CGContext, size: CGSize, time: Double) {
        var random = DemoRandom(seed: UInt64(DemoPhotoList.number(item.id)) &+ (item.revision == nil ? 0 : 7919))
        if item.kind == .screenshot { paintWindow(context, size, &random) } else { paintLandscape(context, size, &random, time) }
    }

    private func color(_ hue: Double, _ saturation: Double, _ brightness: Double) -> CGColor {
        let sector = (hue - hue.rounded(.down)) * 6, part = sector - sector.rounded(.down)
        let low = brightness * (1 - saturation), down = brightness * (1 - saturation * part), up = brightness * (1 - saturation * (1 - part))
        let (red, green, blue) = switch Int(sector) {
        case 0: (brightness, up, low)
        case 1: (down, brightness, low)
        case 2: (low, brightness, up)
        case 3: (low, down, brightness)
        case 4: (up, low, brightness)
        default: (brightness, low, down)
        }
        return CGColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }

    private func paintLandscape(_ context: CGContext, _ size: CGSize, _ random: inout DemoRandom, _ time: Double) {
        let hue = random.unit()
        let sky = CGGradient(colorsSpace: nil, colors: [color(hue, 0.25, 0.98), color(hue + 0.08, 0.6, 0.75)] as CFArray, locations: nil)!
        context.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: size.height), options: [.drawsAfterEndLocation])
        let radius = min(size.width, size.height) * (0.06 + random.unit() * 0.06)
        let x = size.width * (0.15 + random.unit() * 0.5 + time * 0.25), y = size.height * (0.6 + random.unit() * 0.25)
        context.setFillColor(color(0.13, 0.25, 1))
        context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
        for layer in 0..<3 {
            let base = size.height * (0.5 - Double(layer) * 0.16), step = size.width / Double(4 + layer * 2)
            context.setFillColor(color(hue + 0.35 + Double(layer) * 0.04, 0.45, 0.62 - Double(layer) * 0.16))
            context.move(to: .zero)
            var left = -step * random.unit()
            context.addLine(to: CGPoint(x: left, y: base * 0.8))
            while left < size.width {
                let peak = base * (0.8 + random.unit() * 0.4)
                context.addQuadCurve(to: CGPoint(x: left + step, y: base * 0.8), control: CGPoint(x: left + step / 2, y: peak * 1.2))
                left += step
            }
            context.addLine(to: CGPoint(x: size.width, y: 0))
            context.fillPath()
        }
    }

    private func paintWindow(_ context: CGContext, _ size: CGSize, _ random: inout DemoRandom) {
        let hue = random.unit(), unit = min(size.width, size.height) / 20
        context.setFillColor(color(hue, 0.35, 0.85))
        context.fill(CGRect(origin: .zero, size: size))
        let window = CGRect(origin: .zero, size: size).insetBy(dx: unit * 1.5, dy: unit * 1.5)
        context.setFillColor(CGColor(gray: 0.98, alpha: 1))
        context.addPath(CGPath(roundedRect: window, cornerWidth: unit * 0.6, cornerHeight: unit * 0.6, transform: nil))
        context.fillPath()
        for (index, dot) in [0.0, 0.12, 0.35].enumerated() {
            context.setFillColor(color(dot, 0.65, 0.95))
            context.fillEllipse(in: CGRect(x: window.minX + unit * (0.7 + Double(index)), y: window.maxY - unit * 1.2, width: unit * 0.6, height: unit * 0.6))
        }
        var y = window.maxY - unit * 3
        while y > window.minY + unit {
            context.setFillColor(random.next(5) == 0 ? color(hue, 0.6, 0.8) : CGColor(gray: 0.8, alpha: 1))
            context.fill(CGRect(x: window.minX + unit, y: y, width: (window.width - unit * 2) * (0.3 + random.unit() * 0.7), height: unit * 0.4))
            y -= unit * 1.1
        }
    }

    // MARK: Movies

    enum MovieError: Error { case notWritten }

    /// A silent movie in which the sun moves.
    @concurrent
    func writeMovie(seconds: Double, to file: URL) async throws {
        let scale = 640 / Double(max(item.width, item.height))
        // Video needs even numbers.
        let size = CGSize(width: Double(Int(Double(item.width) * scale) / 2 * 2), height: Double(Int(Double(item.height) * scale) / 2 * 2))
        let writer = try AVAssetWriter(url: file, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
        ])
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        // Not the adaptor's own pool: it is handed out without a reference, so the writer can free it before
        // it is used here.
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
            kCVPixelBufferWidthKey: size.width, kCVPixelBufferHeightKey: size.height,
        ] as CFDictionary, &pool)
        guard let pool else { throw MovieError.notWritten }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? MovieError.notWritten }
        writer.startSession(atSourceTime: .zero)
        let rate = 10.0, count = Int(seconds * rate)
        for frame in 0..<count {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(2))
                if writer.status != .writing { throw writer.error ?? MovieError.notWritten }
            }
            guard let buffer = picture(size, time: Double(frame) / Double(count), from: pool),
                  frames.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(rate))) else {
                throw writer.error ?? MovieError.notWritten
            }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: seconds, preferredTimescale: 600))
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? MovieError.notWritten }
    }

    private func picture(_ size: CGSize, time: Double, from pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        paint(context, size: size, time: time)
        return buffer
    }
}
