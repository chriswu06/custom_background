import AppKit
import ApplicationServices
import AVFoundation
import ScreenCaptureKit
import SwiftUI
import UnderlayCore
import os

/// Shows the picture of FaceTime's window, which is out of view, in the Calls panel. Only the picture, without sound, and nothing is kept.
@MainActor @Observable
final class CallMirror: NSObject {
    /// Of the picture. Nil until there is one.
    private(set) var size: CGSize?
    private(set) var problem: String?

    @ObservationIgnored let layer = AVSampleBufferDisplayLayer()
    @ObservationIgnored private var stream: SCStream?
    @ObservationIgnored private var window: CGWindowID?
    @ObservationIgnored private var asked = CGSize.zero
    @ObservationIgnored private var isWorking = false
    @ObservationIgnored private var count = 0
    nonisolated private static let log = Logger(subsystem: "local.underlay.Underlay", category: "calls")

    override init() {
        super.init()
        layer.videoGravity = .resizeAspect
    }

    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Starts, or follows the window if it changed. Called again and again during a call.
    func follow() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            let found = content.windows.filter { $0.owningApplication?.bundleIdentifier == "com.apple.FaceTime" && $0.windowLayer == 0 && $0.frame.width > 150 && $0.frame.height > 150 }
                .max { ($0.isOnScreen ? 1 : 0, $0.frame.width * $0.frame.height) < ($1.isOnScreen ? 1 : 0, $1.frame.width * $1.frame.height) }
            guard let found else { return await stop() }
            if let stream, window == found.windowID {
                if asked != found.frame.size {
                    asked = found.frame.size
                    try await stream.updateConfiguration(Self.configuration(asked))
                }
                return
            }
            await stop()
            let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: found), configuration: Self.configuration(found.frame.size), delegate: self)
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
            try await stream.startCapture()
            (self.stream, window, asked, problem) = (stream, found.windowID, found.frame.size, nil)
            Self.log.notice("mirror started, \(Int(found.frame.width))x\(Int(found.frame.height)), on screen \(found.isOnScreen)")
        } catch {
            Self.log.error("mirror failed: \((error as NSError).domain, privacy: .public) \((error as NSError).code)")
            problem = "FaceTime’s picture can’t be shown here: \(error.localizedDescription)"
            await stop()
        }
    }

    func stop() async {
        let stream = stream
        (self.stream, window, size) = (nil, nil, nil)
        if count > 0 { Self.log.notice("mirror stopped after \(self.count) pictures") }
        count = 0
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        try? await stream?.stopCapture()
    }

    func forget() { problem = nil }

    private static func configuration(_ size: CGSize) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = Int(size.width * 2)
        configuration.height = Int(size.height * 2)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.showsCursor = false
        configuration.capturesAudio = false
        configuration.ignoreShadowsSingleWindow = true
        return configuration
    }

    private func show(_ buffer: CMSampleBuffer) {
        guard stream != nil, let image = buffer.imageBuffer else { return }
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(buffer)
        count += 1
        // Enough to tell afterwards whether the picture moved.
        if count == 1 || count % 300 == 0 { Self.log.notice("mirror has shown \(self.count) pictures") }
        let new = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
        if new != size { size = new }
    }
}

extension CallMirror: SCStreamOutput, SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let about = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              about[.status] as? Int == SCFrameStatus.complete.rawValue else { return }
        // To be shown at once and not at its time.
        if let list = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: true) as? [NSMutableDictionary] {
            list.first?[kCMSampleAttachmentKey_DisplayImmediately as String] = true
        }
        nonisolated(unsafe) let buffer = buffer
        // The stream was told to use the main queue.
        MainActor.assumeIsolated { show(buffer) }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Self.log.error("mirror ended: \((error as NSError).code)")
        Task { @MainActor in await self.stop() }
    }
}

struct CallPicture: NSViewRepresentable {
    let mirror: CallMirror

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = mirror.layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// Puts the windows of FaceTime and Phone out of view without hiding them, because a hidden window has no picture that moves. Through Accessibility, and
/// never on the main thread, as each step waits for FaceTime.
enum CallWindow {
    /// Where macOS lets a window be without being seen: all but one point of it lies past the corner of the last screen.
    @MainActor static var corner: CGPoint? {
        // Accessibility counts from the top left of the first screen.
        guard let first = NSScreen.screens.first, let last = NSScreen.screens.max(by: { $0.frame.maxX < $1.frame.maxX }) else { return nil }
        return CGPoint(x: last.frame.maxX - 1, y: first.frame.maxY - last.frame.minY - 1)
    }

    /// Where the windows were, to put them back. Nil if they can't be moved.
    static func putAway(to corner: CGPoint) -> CGPoint? {
        var before: CGPoint?, isAway = false
        for window in windows() {
            guard let place = place(of: window) else { continue }
            if abs(place.x - corner.x) < 60, abs(place.y - corner.y) < 60 { isAway = true; continue }
            guard move(window, to: corner), let now = Self.place(of: window), abs(now.x - corner.x) < 60, abs(now.y - corner.y) < 60 else { return nil }
            before = place
            isAway = true
        }
        return isAway ? before ?? corner : nil
    }

    static func putBack(to place: CGPoint, from corner: CGPoint) {
        for window in windows() {
            guard let now = Self.place(of: window), abs(now.x - corner.x) < 60, abs(now.y - corner.y) < 60 else { continue }
            _ = move(window, to: place)
        }
    }

    private static func windows() -> [AXUIElement] {
        CallMonitor.apps.flatMap(NSRunningApplication.runningApplications).flatMap { app -> [AXUIElement] in
            let root = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 1)
            var list: CFTypeRef?
            return AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &list) == .success ? list as? [AXUIElement] ?? [] : []
        }
    }

    private static func place(of window: AXUIElement) -> CGPoint? {
        var value: CFTypeRef?, point = CGPoint.zero
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &value) == .success, let value, CFGetTypeID(value) == AXValueGetTypeID(),
              AXValueGetValue(value as! AXValue, .cgPoint, &point) else { return nil }
        return point
    }

    private static func move(_ window: AXUIElement, to point: CGPoint) -> Bool {
        var point = point
        guard let value = AXValueCreate(.cgPoint, &point) else { return false }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
    }
}
