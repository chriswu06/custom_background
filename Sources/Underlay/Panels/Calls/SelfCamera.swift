@preconcurrency import AVFoundation
import SwiftUI

/// Underlay's own picture of you from the Mac's camera, shown where FaceTime has its picture of you, which has FaceTime's buttons on it.
/// FaceTime goes on using the camera at the same time. Nothing is recorded or kept.
@MainActor
final class SelfCamera {
    static let shared = SelfCamera()

    nonisolated(unsafe) let session = AVCaptureSession()
    private var users = 0
    private var isSetUp = false
    /// The session's calls wait, so they are made here and not on the main thread.
    private let queue = DispatchQueue(label: "local.underlay.Underlay.selfCamera")

    static var isAllowed: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .authorized }

    /// macOS asks once, when video is turned on in the Calls tab.
    static func ask() {
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined { AVCaptureDevice.requestAccess(for: .video) { _ in } }
    }

    func start() {
        users += 1
        guard users == 1, Self.isAllowed else { return }
        if !isSetUp, let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) {
            session.addInput(input)
            isSetUp = true
        }
        let session = session
        queue.async { if !session.isRunning { session.startRunning() } }
    }

    func stop() {
        users = max(users - 1, 0)
        guard users == 0 else { return }
        let session = session
        queue.async { if session.isRunning { session.stopRunning() } }
    }
}

/// The camera's picture, filled to its frame and mirrored as in a mirror. Gray with a figure while the camera isn't allowed.
struct SelfCameraView: View {
    var body: some View {
        if SelfCamera.isAllowed {
            Preview()
                .onAppear { SelfCamera.shared.start() }
                .onDisappear { SelfCamera.shared.stop() }
        } else {
            Rectangle().fill(Color(white: 0.16))
                .overlay { Image(systemName: "person.fill").font(.system(size: 22)).foregroundStyle(.white.opacity(0.5)) }
        }
    }

    private struct Preview: NSViewRepresentable {
        func makeNSView(context: Context) -> NSView {
            let view = PictureView()
            let layer = AVCaptureVideoPreviewLayer(session: SelfCamera.shared.session)
            layer.videoGravity = .resizeAspectFill
            if let connection = layer.connection, connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = true
            }
            view.layer = layer
            view.wantsLayer = true
            return view
        }

        func updateNSView(_ view: NSView, context: Context) {}
    }
}
