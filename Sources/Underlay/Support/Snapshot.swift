import AppKit
import SwiftUI
import UnderlayCore

/// `--demo --snapshot <path>`: renders the week view to a PNG and quits. No panel and no hotkey.
/// It draws through an offscreen window because `ImageRenderer` cannot draw buttons or scroll views.
@MainActor
enum Snapshot {
    private static let size = NSSize(width: 1200, height: 800)

    /// One tab with its made-up content, in both appearances. Nothing comes on screen.
    static func write(_ panel: PanelID, to path: String) async {
        let overlay = OverlayState()
        overlay.isInteractive = true
        overlay.panels = PanelID.allCases
        let context = PanelContext(overlay: overlay, isDemo: true, showTranslucent: {}, stepBack: {}, show: { _ in }, openSettings: { _ in }, showCalendar: { _ in },
                                   showCode: { _ in }, showPage: { _ in }, showMap: { _ in }, notify: { _ in }, setQuiet: { _ in 0 })
        guard let content = PanelRegistry.types[panel]?.init(context: context) else { return NSApp.terminate(nil) }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = content.view
        content.didShow()
        for (name, appearance, shade) in [("", NSAppearance.Name.darkAqua, 0.12), ("-light", .aqua, 0.95)] {
            window.appearance = NSAppearance(named: appearance)
            window.backgroundColor = NSColor(white: shade, alpha: 1) // stands in for the blur
            content.view.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .seconds(1))
            guard let frame = window.contentView?.superview, let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { continue }
            frame.cacheDisplay(in: frame.bounds, to: bitmap)
            let picture = NSImage(size: size, flipped: false) { area in
                NSColor(white: shade, alpha: 1).setFill()
                area.fill()
                return bitmap.draw(in: area)
            }
            let file = URL(filePath: path).deletingPathExtension().path(percentEncoded: false) + name + ".png"
            try? picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])?.write(to: URL(filePath: file))
        }
        content.shutDown()
        NSApp.terminate(nil)
    }

    static func write(store: CalendarStore, to path: String) async {
        await store.refresh()
        let overlay = OverlayState()
        overlay.isInteractive = true
        let view = WeekView(store: store, overlay: overlay)
            .background(Color(red: 30 / 255, green: 30 / 255, blue: 30 / 255)) // stands in for the blur
            .environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(500)) // lets onAppear scroll to the opening hour

        do {
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                throw CocoaError(.fileWriteUnknown)
            }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try png.write(to: URL(fileURLWithPath: path))
        } catch {
            FileHandle.standardError.write(Data("snapshot failed: \(error)\n".utf8))
            exit(1)
        }
        NSApp.terminate(nil)
    }
}
