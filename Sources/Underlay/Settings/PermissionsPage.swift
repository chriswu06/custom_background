import ApplicationServices
import Contacts
import Photos
import SwiftUI
import UnderlayCore

struct PermissionsPage: View {
    @State private var hasFullDiskAccess = Permissions.hasFullDiskAccess
    @State private var hasAccessibility = Permissions.hasAccessibility
    @State private var contacts = ContactsBook.currentAccess
    @State private var photos = Permissions.photos
    @State private var clipboard = SystemClipboard().access

    var body: some View {
        Form {
            Section {
                row("Full Disk Access", isOn: hasFullDiskAccess, page: "Privacy_AllFiles")
            } footer: {
                SettingsNote("For reading your messages and your call history in the Messages and Calls panels. Nothing else uses it. After a change macOS may ask you to reopen Underlay.")
            }
            Section {
                row("Accessibility", isOn: hasAccessibility, page: "Privacy_Accessibility")
            } footer: {
                SettingsNote("For reactions and edits in the Messages panel, and for muting and hanging up in the Calls panel. Underlay makes them in the Messages, FaceTime and Phone apps. Nothing else uses it.")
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
                row("Clipboard", isOn: clipboard == .allowed, text: clipboard == .asks ? "Asks Each Time" : nil, page: "Privacy_Pasteboard")
            } footer: {
                SettingsNote(clipboard == .notAsked
                    ? "For the Clipboard panel. Open the panel and choose Start first. Until then Underlay isn’t in macOS’s list."
                    : "For the Clipboard panel, which records only while this is on. If Underlay isn’t listed under Paste from Other Apps, macOS allows it without asking.")
            }
        }
        .task {
            // macOS does not tell an app when these change.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                hasFullDiskAccess = Permissions.hasFullDiskAccess
                hasAccessibility = Permissions.hasAccessibility
                contacts = ContactsBook.currentAccess
                photos = Permissions.photos
                clipboard = SystemClipboard().access
            }
        }
    }

    private func row(_ title: String, isOn: Bool, text: String? = nil, page: String) -> some View {
        LabeledContent(title) {
            Label(text ?? (isOn ? "On" : "Off"), systemImage: isOn ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isOn ? .green : .secondary)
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

    static var photos: PHAuthorizationStatus { PHPhotoLibrary.authorizationStatus(for: .readWrite) }
}
