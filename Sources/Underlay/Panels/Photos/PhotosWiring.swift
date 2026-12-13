import AppKit
import UnderlayCore

extension PhotoText {
    /// With the clock and first weekday chosen in Settings.
    @MainActor static var current: PhotoText {
        let calendar = AppSettings().geometry.calendar
        return PhotoText(locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar)
    }
}

/// Puts the panel's parts together, for real or with made-up photos.
@MainActor
enum PhotosWiring {
    static func model(_ context: PanelContext) -> PhotosModel {
        // In demo mode nothing of PhotoKit is made at all.
        let source: any PhotoSource = context.isDemo ? DemoPhotos() : PhotoKitSource()
        return PhotosModel(source: source, outside: context.isDemo ? demoOutside(context) : outside(context), defaults: .standard)
    }

    private static func outside(_ context: PanelContext) -> PhotosOutside {
        PhotosOutside(openPhotos: PhotosApp.open, showInPhotos: PhotosApp.show, openPrivacySettings: {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!)
        }, copy: { file in
            copy(file, to: .general)
            return "Copied"
        }, leave: context.showTranslucent)
    }

    static func copy(_ file: URL, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.writeObjects([file as NSURL])
    }

    /// Opens nothing, and leaves the clipboard alone.
    private static func demoOutside(_ context: PanelContext) -> PhotosOutside {
        PhotosOutside(openPhotos: { try await Task.sleep(for: .seconds(1.2)) }, showInPhotos: { _ in }, openPrivacySettings: {},
                      copy: { "Demo: \($0.lastPathComponent) would be on the clipboard now." }, leave: context.showTranslucent)
    }
}
