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
    /// Of the picture, in pixels. Nil until there is one.
    private(set) var size: CGSize?
    /// Of FaceTime's window, in points.
    private(set) var points: CGSize?
    private(set) var problem: String?
    /// Where FaceTime's own controls are in the picture, to cover them. Nil until they were looked for.
    private(set) var chrome: CallChrome?

    let layer: AVSampleBufferDisplayLayer
    /// The layer's, fed from the stream's own queue, not the main thread, so that the main thread being busy drops no pictures. It may be
    /// fed from any one queue.
    nonisolated(unsafe) private let renderer: AVSampleBufferVideoRenderer
    @ObservationIgnored private var stream: SCStream?
    @ObservationIgnored private var window: CGWindowID?
    @ObservationIgnored private var asked = CGSize.zero
    @ObservationIgnored private var scale: CGFloat = 2
    @ObservationIgnored private var isWorking = false
    @ObservationIgnored private var isLooking = false
    nonisolated private let frames = DispatchQueue(label: "local.underlay.Underlay.callMirror", qos: .userInteractive)
    nonisolated private let state = OSAllocatedUnfairLock(initialState: Frames())
    nonisolated private static let log = Logger(subsystem: "local.underlay.Underlay", category: "calls")

    private struct Frames {
        var isOn = false
        var count = 0
        var size: CGSize?
    }

    override init() {
        let layer = AVSampleBufferDisplayLayer()
        self.layer = layer
        renderer = layer.sampleBufferRenderer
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
            if found.frame.size != points { points = found.frame.size }
            if let stream, window == found.windowID {
                if asked != found.frame.size {
                    asked = found.frame.size
                    try await stream.updateConfiguration(Self.configuration(asked, scale: scale))
                }
                return
            }
            await stop()
            let filter = SCContentFilter(desktopIndependentWindow: found)
            // The pixels of the screen the window is on: 2 on a Retina screen, 1 on most others. Asking for 2 everywhere blew up a 1 one.
            let scale = CGFloat(max(filter.pointPixelScale, 1))
            let stream = SCStream(filter: filter, configuration: Self.configuration(found.frame.size, scale: scale), delegate: self)
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: frames)
            state.withLock { $0 = Frames(isOn: true) }
            try await stream.startCapture()
            (self.stream, window, asked, self.scale, problem) = (stream, found.windowID, found.frame.size, scale, nil)
            Self.log.notice("mirror started, \(Int(found.frame.width))x\(Int(found.frame.height)) at \(scale)x, on screen \(found.isOnScreen)")
        } catch {
            Self.log.error("mirror failed: \((error as NSError).domain, privacy: .public) \((error as NSError).code)")
            problem = "FaceTime’s picture can’t be shown here: \(error.localizedDescription)"
            await stop()
        }
    }

    /// Where FaceTime's controls are now. Often: they come and go, and the picture of you can be moved.
    func lookForChrome() async {
        guard !isLooking, let points else { return }
        isLooking = true
        defer { isLooking = false }
        let chrome = await Task.detached { CallWindow.chrome(of: points) }.value
        if stream != nil, chrome != self.chrome { self.chrome = chrome }
    }

    func stop() async {
        let stream = stream
        (self.stream, window, size, points, chrome) = (nil, nil, nil, nil, nil)
        let count = state.withLock { state in
            defer { state = Frames() }
            return state.count
        }
        if count > 0 { Self.log.notice("mirror stopped after \(count) pictures") }
        renderer.flush(removingDisplayedImage: true, completionHandler: nil)
        try? await stream?.stopCapture()
    }

    func forget() { problem = nil }

    private static func configuration(_ size: CGSize, scale: CGFloat) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = Int((size.width * scale).rounded())
        configuration.height = Int((size.height * scale).rounded())
        // Every pixel the window has. "Automatic" may choose fewer.
        configuration.captureResolution = .best
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        // More often than FaceTime's 30 pictures a second, so that none falls between two looks; an unchanged window sends nothing.
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        configuration.queueDepth = 5
        configuration.showsCursor = false
        configuration.capturesAudio = false
        configuration.ignoreShadowsSingleWindow = true
        return configuration
    }
}

extension CallMirror: SCStreamOutput, SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let about = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              about[.status] as? Int == SCFrameStatus.complete.rawValue, let image = buffer.imageBuffer else { return }
        let new = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
        let seen = state.withLock { state -> (count: Int, changed: Bool)? in
            guard state.isOn else { return nil }
            state.count += 1
            defer { state.size = new }
            return (state.count, state.size != new)
        }
        guard let seen else { return }
        // To be shown at once and not at its time.
        if let list = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: true) as? [NSMutableDictionary] {
            list.first?[kCMSampleAttachmentKey_DisplayImmediately as String] = true
        }
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(buffer)
        // Enough to tell afterwards whether the picture moved.
        if seen.count == 1 || seen.count % 300 == 0 { Self.log.notice("mirror has shown \(seen.count) pictures") }
        if seen.changed { Task { @MainActor in if self.state.withLock({ $0.isOn }) { self.size = new } } }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Self.log.error("mirror ended: \((error as NSError).code)")
        Task { @MainActor in await self.stop() }
    }
}

struct CallPicture: NSViewRepresentable {
    let mirror: CallMirror

    func makeNSView(context: Context) -> NSView {
        let view = PictureView()
        view.layer = mirror.layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// A view that only shows a layer: Underlay's buttons over it get every click, and the layer has the screen's pixels.
final class PictureView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        layer?.contentsScale = window?.backingScaleFactor ?? 2
    }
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
        for (window, _) in windows() {
            guard let place = place(of: window) else { continue }
            if abs(place.x - corner.x) < 60, abs(place.y - corner.y) < 60 { isAway = true; continue }
            guard move(window, to: corner), let now = Self.place(of: window), abs(now.x - corner.x) < 60, abs(now.y - corner.y) < 60 else { return nil }
            before = place
            isAway = true
        }
        return isAway ? before ?? corner : nil
    }

    /// `size`: FaceTime's window had another size before Underlay made it larger.
    static func putBack(to place: CGPoint, from corner: CGPoint, size: CGSize? = nil) {
        for (window, app) in windows() {
            guard let now = Self.place(of: window), abs(now.x - corner.x) < 60, abs(now.y - corner.y) < 60 else { continue }
            if let size, app == "com.apple.FaceTime" { _ = resize(window, to: size) }
            _ = move(window, to: place)
        }
    }

    /// Makes FaceTime's window in the corner as large as the space it is shown in, with its shape kept. FaceTime draws the picture, and asks
    /// the other side for it, at the size of its window, so a small one blown up to the tab was blurred. The size it had, if it changed.
    static func fit(into space: CGSize, at corner: CGPoint) -> CGSize? {
        for (window, app) in windows() where app == "com.apple.FaceTime" {
            guard let now = place(of: window), abs(now.x - corner.x) < 60, abs(now.y - corner.y) < 60, let before = size(of: window) else { continue }
            let wanted = CallChrome.fit(before, into: space)
            guard CallChrome.needsResizing(before, to: wanted), resize(window, to: wanted) else { return nil }
            // macOS may move a window that grew; it goes back past the corner.
            if let moved = place(of: window), abs(moved.x - corner.x) > 1 || abs(moved.y - corner.y) > 1 { _ = move(window, to: corner) }
            return before
        }
        return nil
    }

    /// FaceTime's controls in its window of this size, found through Accessibility, to be covered in the copy here, so that only Underlay's
    /// buttons are seen. Only roles and frames are read, never a title or a name.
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
        var selfView: CGRect?, controls: [CGRect] = []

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
                } else {
                    controls.append(rect)
                }
            }
            let inner = (rect.map { holders + [$0] } ?? holders)
            for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(child, holders: depth == 0 ? [] : inner, depth: depth + 1) }
        }
        walk(window, holders: [], depth: 0)
        // A control inside the picture of you is under Underlay's camera already.
        let outside = controls.filter { control in selfView.map { !$0.insetBy(dx: -2, dy: -2).contains(control) } ?? true }
        return CallChrome(window: size, selfView: selfView, controls: CallChrome.patches(outside, in: size))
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

    /// With the app each belongs to.
    private static func windows() -> [(window: AXUIElement, app: String)] {
        CallMonitor.apps.flatMap(NSRunningApplication.runningApplications).flatMap { app -> [(window: AXUIElement, app: String)] in
            let root = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 1)
            var list: CFTypeRef?
            let windows = AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &list) == .success ? list as? [AXUIElement] ?? [] : []
            return windows.map { ($0, app.bundleIdentifier ?? "") }
        }
    }

    private static func size(of window: AXUIElement) -> CGSize? {
        var value: CFTypeRef?, size = CGSize.zero
        guard AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &value) == .success, let value, CFGetTypeID(value) == AXValueGetTypeID(),
              AXValueGetValue(value as! AXValue, .cgSize, &size) else { return nil }
        return size
    }

    private static func resize(_ window: AXUIElement, to size: CGSize) -> Bool {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return false }
        return AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) == .success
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
