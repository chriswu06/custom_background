import ServiceManagement
import SwiftUI
import UnderlayCore

struct SettingsView: View {
    @State var opacity: Double
    let setOpacity: (Double) -> Void

    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Slider(value: $opacity, in: AppSettings.opacityRange) {
                    Text("Translucency")
                } minimumValueLabel: {
                    Text("10%").font(.caption)
                } maximumValueLabel: {
                    Text("100%").font(.caption)
                }
                .onChange(of: opacity) { setOpacity(opacity) }
            } footer: {
                Text("How solid the calendar is in Translucent. Front is always at full strength.").foregroundStyle(.secondary)
            }
            Section {
                Toggle("Launch at login", isOn: Binding(get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                                                        set: setLaunchAtLogin))
                if loginStatus == .requiresApproval {
                    LabeledContent("macOS needs your approval") {
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let loginError { Text(loginError).foregroundStyle(.red).textSelection(.enabled) }
            } footer: {
                Text("Launch at login works best when Underlay.app is in /Applications.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 290)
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
