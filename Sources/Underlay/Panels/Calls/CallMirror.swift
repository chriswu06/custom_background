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
    /// Where FaceTime's own controls are in the picture, to leave them out. Nil until they were looked for.
    private(set) var chrome: CallChrome?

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
            // Again each time: the controls come and go, and the picture of you can be moved.
            let frame = found.frame
            let chrome = await Task.detached { CallWindow.chrome(of: frame.size) }.value
            if chrome != self.chrome { self.chrome = chrome }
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
        (self.stream, window, size, chrome) = (nil, nil, nil, nil)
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

    /// FaceTime's controls in its window of this size, found through Accessibility: what it shows over the picture is left out of the copy here,
    /// so that only Underlay's buttons are seen.
    static func chrome(of size: CGSize) -> CallChrome? {
        guard AXIsProcessTrusted(), size.width > 0, size.height > 0 else { return nil }
        let windows = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.FaceTime").flatMap { app -> [AXUIElement] in
            let root = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 1)
            return value(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
        }
        guard let window = windows.first(where: { frame(of: $0).map { abs($0.width - size.width) < 3 && abs($0.height - size.height) < 3 } ?? false }),
              let origin = frame(of: window)?.origin else { return nil }
        let bounds = CGRect(origin: .zero, size: size), area = size.width * size.height
        var top: CGFloat = 0, bottom: CGFloat = 0, selfView: CGRect?, others: [CGRect] = []

        /// `holders`: the frames of the elements around this one, the nearest last.
        func walk(_ element: AXUIElement, holders: [CGRect], depth: Int) {
            guard depth < 25 else { return }
            let rect = frame(of: element).map { $0.offsetBy(dx: -origin.x, dy: -origin.y) }.map { $0.intersection(bounds) }
            // A control is small: what fills much of the window is the picture itself.
            if let rect, !rect.isNull, rect.width > 0, rect.height > 0, rect.width * rect.height < area * 0.15, depth > 0,
               controlRoles.contains(string(element, kAXRoleAttribute)) {
                // FaceTime's picture of you: the smallest element around a control that is a tile of the window, not the window itself.
                if let tile = holders.last(where: { $0.width * $0.height > area * 0.015 && $0.width * $0.height < area * 0.4 }) {
                    if selfView == nil || tile.width * tile.height > selfView!.width * selfView!.height { selfView = tile }
                } else if rect.midY < size.height * 0.3 {
                    top = max(top, rect.maxY)
                } else if rect.midY > size.height * 0.7 {
                    bottom = max(bottom, size.height - rect.minY)
                } else {
                    others.append(rect.insetBy(dx: -4, dy: -4))
                }
            }
            let inner = (rect.map { holders + [$0] } ?? holders)
            for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(child, holders: depth == 0 ? [] : inner, depth: depth + 1) }
        }
        walk(window, holders: [], depth: 0)
        // A little more than the controls, for their shadows; never most of the picture.
        return CallChrome(window: size, top: min(top > 0 ? top + 8 : 0, size.height * 0.35), bottom: min(bottom > 0 ? bottom + 8 : 0, size.height * 0.35),
                          selfView: selfView, others: others)
    }

    private static let controlRoles: Set<String> = [kAXButtonRole, kAXCheckBoxRole, kAXMenuButtonRole, kAXPopUpButtonRole, kAXStaticTextRole, kAXTextFieldRole,
                                                    kAXSliderRole, kAXRadioButtonRole, kAXDisclosureTriangleRole, kAXImageRole]

    private static func frame(of element: AXUIElement) -> CGRect? {
        var point = CGPoint.zero, size = CGSize.zero
        guard let place = value(element, kAXPositionAttribute), CFGetTypeID(place) == AXValueGetTypeID(), AXValueGetValue(place as! AXValue, .cgPoint, &point),
              let extent = value(element, kAXSizeAttribute), CFGetTypeID(extent) == AXValueGetTypeID(), AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func string(_ element: AXUIElement, _ name: String) -> String { value(element, name) as? String ?? "" }

    /// Brings the app's windows above the others, which macOS doesn't always do for an app that was asked to come to the front.
    static func raise(_ app: pid_t) {
        let root = AXUIElementCreateApplication(app)
        AXUIElementSetMessagingTimeout(root, 1)
        AXUIElementSetAttributeValue(root, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        var list: CFTypeRef?
        guard AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &list) == .success else { return }
        for window in list as? [AXUIElement] ?? [] { AXUIElementPerformAction(window, kAXRaiseAction as CFString) }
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

/// Where FaceTime's own controls are in its window, in points from its top left.
struct CallChrome: Equatable, Sendable {
    var window: CGSize
    /// The band at the top with the name, the window's buttons and the button for sharing the screen. Left out.
    var top: CGFloat
    /// A band at the foot with controls, if FaceTime has one. Left out.
    var bottom: CGFloat
    /// FaceTime's picture of you and its buttons. Covered by Underlay's own picture from the camera.
    var selfView: CGRect?
    /// Any other control over the picture. Covered.
    var others: [CGRect]

    /// The part of the window that is shown.
    var shown: CGRect { CGRect(x: 0, y: top, width: window.width, height: max(window.height - top - bottom, 1)) }
}
