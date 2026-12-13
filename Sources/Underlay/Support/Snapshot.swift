import AppKit
import SwiftUI
import UnderlayCore

/// `--demo --snapshot <path>`: renders the week view to a PNG and quits. No panel and no hotkey.
/// It draws through an offscreen window because `ImageRenderer` cannot draw buttons or scroll views.
@MainActor
enum Snapshot {
    private static let size = NSSize(width: 1200, height: 800)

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
