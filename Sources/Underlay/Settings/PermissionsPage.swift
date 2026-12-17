import ApplicationServices
import Contacts
import CoreBluetooth
import Photos
import SwiftUI
import UnderlayCore

struct PermissionsPage: View {
    @State private var hasFullDiskAccess = Permissions.hasFullDiskAccess
    @State private var hasAccessibility = Permissions.hasAccessibility
    @State private var hasScreen = CallMirror.isAllowed
    @State private var contacts = ContactsBook.currentAccess
    @State private var photos = Permissions.photos
    @State private var clipboard = SystemClipboard().access
    @State private var location = MacLocation.shared.status
    @State private var bluetooth = CBManager.authorization
    @State private var camera = SelfCamera.isAllowed

    var body: some View {
        Form {
            if !hasAccessibility || !hasScreen {
                Section {
                    Label("On in System Settings but Off here? After an update macOS can go on waiting for the old version. Ask Again… forgets that, and macOS asks anew.", systemImage: "info.circle").font(.callout)
                }
            }
            Section {
                row("Full Disk Access", isOn: hasFullDiskAccess, page: "Privacy_AllFiles")
            } footer: {
                SettingsNote("For reading your messages and your call history in the Messages and Calls panels. Nothing else uses it. After a change macOS may ask you to reopen Underlay.")
            }
            Section {
                row("Accessibility", isOn: hasAccessibility, page: "Privacy_Accessibility", again: Permissions.askAgainForAccessibility)
            } footer: {
                SettingsNote("For reactions, replies and edits in the Messages panel, and for muting, hanging up and FaceTime’s picture in the Calls panel. Underlay makes them in the Messages, FaceTime and Phone apps. Nothing else uses it.")
            }
            Section {
                row("Screen Recording", isOn: hasScreen, page: "Privacy_ScreenCapture", again: Permissions.askAgainForScreen)
            } footer: {
                SettingsNote("Only for showing FaceTime’s picture in the Calls panel, if you turn that on in Settings → Panels → Calls. Underlay looks at no other window, takes no sound and keeps nothing.")
            }
            Section {
                row("Camera", isOn: camera, page: "Privacy_Camera")
            } footer: {
                SettingsNote("Only for your own picture in the Calls tab during a FaceTime video call, after you click Video Here. It is shown and kept nowhere. macOS asks the first time.")
            }
            Section {
                row("Contacts", isOn: contacts == .authorized, page: "Privacy_Contacts")
            } footer: {
                SettingsNote(contacts == .notDetermined
                    ? "For names instead of numbers in the Messages and Calls panels. Open one of them and choose Show Names from Contacts… first. Until then Underlay isn’t in macOS’s list."
                    : "For names instead of numbers in the Messages and Calls panels. Nothing else uses it.")
            }
            Section {
                row("Photos", isOn: photos == .authorized || photos == .limited, text: photos == .limited ? "Some Photos" : nil, page: "Privacy_Photos")
            } footer: {
                SettingsNote(photos == .notDetermined
                    ? "For the Photos panel, which only looks. Open the panel and choose Show My Photos… first. Until then Underlay isn’t in macOS’s list."
                    : "For the Photos panel, which only looks. Nothing else uses it.")
            }
            Section {
                row("Location", isOn: location == .authorizedAlways, page: "Privacy_LocationServices")
            } footer: {
                SettingsNote(location == .notDetermined
                    ? "For the weather where you are, and for your place on Waze’s map in the Maps panel. macOS asks when you open one of them."
                    : "For the weather where you are, and for your place on Waze’s map in the Maps panel. Open-Meteo gets it to about a kilometer, Waze exactly, and Apple looks up the name of the place.")
            }
            Section {
                row("Clipboard", isOn: clipboard == .allowed, text: clipboard == .asks ? "Asks Each Time" : nil, page: "Privacy_Pasteboard")
            } footer: {
                SettingsNote(clipboard == .notAsked
                    ? "For the Clipboard panel. Open the panel and choose Start first. Until then Underlay isn’t in macOS’s list."
                    : "For the Clipboard panel, which records only while this is on. If Underlay isn’t listed under Paste from Other Apps, macOS allows it without asking.")
            }
            Section {
                row("Bluetooth", isOn: bluetooth == .allowedAlways, page: "Privacy_Bluetooth")
            } footer: {
                SettingsNote("For the Bluetooth switch in the Controls tab, which turns it on and off and does nothing else. macOS asks the first time you click it.")
            }
            Section {
                row("Automation", isOn: false, text: "Asked for Each App", page: "Privacy_Automation")
            } footer: {
                SettingsNote("Underlay controls Spotify, Photos and Messages for their tabs, and System Events for dark mode and the Dock in the Controls tab. macOS asks once for each, the first time.")
            }
        }
        .task {
            // macOS does not tell an app when these change.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                hasFullDiskAccess = Permissions.hasFullDiskAccess
                hasAccessibility = Permissions.hasAccessibility
                hasScreen = CallMirror.isAllowed
                contacts = ContactsBook.currentAccess
                photos = Permissions.photos
                clipboard = SystemClipboard().access
                location = MacLocation.shared.status
                bluetooth = CBManager.authorization
                camera = SelfCamera.isAllowed
            }
        }
    }

    private func row(_ title: String, isOn: Bool, text: String? = nil, page: String, again: (() -> Void)? = nil) -> some View {
        LabeledContent(title) {
            Label(text ?? (isOn ? "On" : "Off"), systemImage: isOn ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isOn ? .green : .secondary)
            if let again, !isOn { Button("Ask Again…", action: again) }
            Button("Open System Settings…") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(page)")!)
            }
        }
    }
}

/// What macOS has allowed. Looking never shows a prompt.
enum Permissions {
    /// There is no question to ask macOS, so this tries a file that only Full Disk Access opens. Its content is not read.
    static var hasFullDiskAccess: Bool {
        let file = URL.homeDirectory.appending(path: "Library/Application Support/com.apple.TCC/TCC.db")
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        try? handle.close()
        return true
    }

    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    static func askAgainForAccessibility() {
        Task {
            await forget("Accessibility")
            AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
    }

    static func askAgainForScreen() {
        Task {
            await forget("ScreenCapture")
            CGRequestScreenCaptureAccess()
        }
    }

    /// macOS remembers the version it was told to trust. For another one its switch does nothing, and turning it off and on doesn't help
    /// (seen 2026-12-13). Only Underlay's own entry goes.
    private static func forget(_ service: String) async {
        guard let id = Bundle.main.bundleIdentifier else { return }
        await withCheckedContinuation { done in
            let tool = Process()
            tool.executableURL = URL(filePath: "/usr/bin/tccutil")
            tool.arguments = ["reset", service, id]
            tool.terminationHandler = { _ in done.resume() }
            do { try tool.run() } catch {
                tool.terminationHandler = nil
                done.resume()
            }
        }
    }

    static var photos: PHAuthorizationStatus { PHPhotoLibrary.authorizationStatus(for: .readWrite) }
}
