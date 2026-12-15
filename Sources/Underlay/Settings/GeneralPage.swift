import ServiceManagement
import SwiftUI

struct GeneralPage: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle("Show in Dock", isOn: $model.showsInDock)
                LaunchAtLoginToggle()
            } footer: {
                SettingsNote("Underlay runs from its icon in the menu bar and its shortcuts, with no icon or dot in the Dock. With Show in Dock on, the Dock shows it with a dot, and a click on it brings back Translucent. Launch at login works best when Underlay.app is in /Applications.")
            }
            Section {
                LabeledContent("Version", value: Self.version)
                if AppUpdates.isAvailable {
                    LabeledContent("Updates") {
                        Button("Check for Updates…") {
                            // Front would cover what Sparkle shows.
                            model.controller.host.context.showTranslucent()
                            AppUpdates.check()
                        }
                    }
                }
            } footer: {
                SettingsNote(AppUpdates.isAvailable
                    ? "Underlay asks GitHub for a newer version only when you click this. It isn’t signed by Apple yet, so after an update macOS may have turned off Full Disk Access, Accessibility, Contacts, Photos or clipboard access. The Permissions page shows which."
                    : "This copy was built on a Mac, not downloaded, so it doesn’t update itself.")
            }
        }
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development build"
    }
}

/// Rows for a group of settings.
struct LaunchAtLoginToggle: View {
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    var body: some View {
        Toggle("Launch at login", isOn: Binding(get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                                                set: setLaunchAtLogin))
        if loginStatus == .requiresApproval {
            LabeledContent("macOS needs your approval") {
                Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            }
        }
        if let loginError { Text(loginError).foregroundStyle(.red).textSelection(.enabled) }
    }

    private func setLaunchAtLogin(_ isOn: Bool) {
        do {
            if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        loginStatus = SMAppService.mainApp.status
    }
}
