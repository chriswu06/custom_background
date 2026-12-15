import AppKit
import ImageIO
import UnderlayCore

/// For Match wallpaper: looks at the part of the wallpaper behind the window, when it may have changed: another desktop, another
/// display, the window moved, and every half minute for a new picture or one that changes with the time of day. Only the picture's
/// brightness and colors are kept, worked out from a small copy of it.
@MainActor
final class WallpaperWatch {
    private let window: NSWindow
    private let onLook: (WallpaperLook?) -> Void
    private var timer: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    /// What was looked at last: the picture, when it was changed, and where the window was on it.
    private var seen: (URL, Date?, CGRect)?
    private(set) var look: WallpaperLook?

    init(window: NSWindow, onLook: @escaping (WallpaperLook?) -> Void) {
        self.window = window
        self.onLook = onLook
        let workspace = NSWorkspace.shared.notificationCenter, center = NotificationCenter.default
        let watched: [(NotificationCenter, Notification.Name, Any?)] = [
            (workspace, NSWorkspace.activeSpaceDidChangeNotification, nil),
            (center, NSApplication.didChangeScreenParametersNotification, nil),
            (center, NSWindow.didMoveNotification, window),
            (center, NSWindow.didResizeNotification, window),
            (center, NSWindow.didChangeScreenNotification, window),
        ]
        observers = watched.map { center, name, object in
            (center, center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.check() }
            })
        }
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        check()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        for (center, observer) in observers { center.removeObserver(observer) }
        observers = []
    }

    private func check() {
        guard let screen = window.screen ?? NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return report(nil) }
        let changed = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        // Where the window is on the screen, from 0 to 1, rounded so that a small move asks for nothing.
        let frame = screen.frame, part = window.frame.intersection(frame)
        let place = CGRect(x: ((part.minX - frame.minX) / frame.width * 20).rounded() / 20, y: ((frame.maxY - part.maxY) / frame.height * 20).rounded() / 20,
                           width: (part.width / frame.width * 20).rounded() / 20, height: (part.height / frame.height * 20).rounded() / 20)
        if let seen, seen.0 == url, seen.1 == changed, seen.2 == place { return }
        seen = (url, changed, place)
        let aspect = frame.width / max(frame.height, 1)
        Task.detached(priority: .utility) { [weak self] in
            let pixels = Self.pixels(of: url, screenAspect: aspect, place: place)
            await self?.report(pixels.flatMap(WallpaperLook.init(pixels:)))
        }
    }

    private func report(_ look: WallpaperLook?) {
        guard look != self.look || look == nil else { return }
        self.look = look
        onLook(look)
    }

    /// Up to 24 × 16 pixels of the part of the picture behind `place`, with the picture filling the screen as macOS shows it by default.
    /// Nil for what isn't a picture, such as a moving wallpaper.
    nonisolated private static func pixels(of url: URL, screenAspect: CGFloat, place: CGRect) -> [WallpaperLook.Pixel]? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 160,
                       kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        // Filling the screen cuts off the sides or the top and bottom.
        let width = CGFloat(image.width), height = CGFloat(image.height)
        var shown = CGRect(x: 0, y: 0, width: width, height: height)
        if width / height > screenAspect {
            shown.size.width = height * screenAspect
            shown.origin.x = (width - shown.width) / 2
        } else {
            shown.size.height = width / screenAspect
            shown.origin.y = (height - shown.height) / 2
        }
        let behind = CGRect(x: shown.minX + place.minX * shown.width, y: shown.minY + place.minY * shown.height,
                            width: max(1, place.width * shown.width), height: max(1, place.height * shown.height)).integral
        guard let part = image.cropping(to: behind) else { return nil }
        let columns = 24, rows = 16
        var bytes = [UInt8](repeating: 0, count: columns * rows * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(part, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        guard drawn else { return nil }
        return stride(from: 0, to: bytes.count, by: 4).map {
            WallpaperLook.Pixel(red: Double(bytes[$0]) / 255, green: Double(bytes[$0 + 1]) / 255, blue: Double(bytes[$0 + 2]) / 255)
        }
    }
}
