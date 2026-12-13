import ServiceManagement
import SwiftUI

struct GeneralPage: View {
    var body: some View {
        Form {
            Section {
                LaunchAtLoginToggle()
            } footer: {
                SettingsNote("Launch at login works best when Underlay.app is in /Applications.")
            }
            Section {
                LabeledContent("Version", value: Self.version)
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
