import SwiftUI
import UniformTypeIdentifiers
import UnderlayCore

struct ScreenTimeView: View {
    let model: ScreenTimeModel
    let overlay: OverlayState

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Screen Time", overlay: overlay) {
                if model.isOn { Button("Stop…") { if Prompts.stopScreenTime() { model.stop() } } }
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var content: some View {
        if !model.isOn {
            ContentUnavailableView {
                Label("See Where the Day Goes", systemImage: "hourglass")
            } description: {
                Text("Underlay notes how long each app is in front, while you are there. Only today and yesterday are kept, only on this Mac, and nothing about what is in the windows.")
            } actions: {
                Button("Start") {
                    model.start()
                    SharedScreenTime.look()
                }
                .buttonStyle(.borderedProminent)
            }
        } else if model.apps.isEmpty {
            ContentUnavailableView("Just Started", systemImage: "hourglass", description: Text("Apps are listed here once they were in front for a minute."))
        } else {
            list
        }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(ScreenTimeModel.text(model.total)).font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text("today").font(.title3).foregroundStyle(.secondary)
                    Spacer()
                    if model.yesterday >= 60 { Text("Yesterday \(ScreenTimeModel.text(model.yesterday))").foregroundStyle(.secondary).monospacedDigit() }
                }
                .padding(.bottom, 14)
                let apps = model.apps, longest = apps.first?.seconds ?? 1
                ForEach(apps) { use in row(use, part: use.seconds / longest) }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
    }

    private func row(_ use: ScreenTimeModel.Use, part: Double) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: UsedAppIcons.icon(for: use.app.id)).resizable().scaledToFit().frame(width: 28, height: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(use.app.name).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(ScreenTimeModel.text(use.seconds)).foregroundStyle(.secondary).monospacedDigit()
                }
                GeometryReader { area in
                    Capsule().fill(Color.accentColor.opacity(0.8)).frame(width: max(5, area.size.width * part))
                }
                .frame(height: 5)
                .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

@MainActor
private enum UsedAppIcons {
    private static var icons: [String: NSImage] = [:]

    static func icon(for id: String) -> NSImage {
        if let icon = icons[id] { return icon }
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        let icon = app.map { NSWorkspace.shared.icon(forFile: $0.path(percentEncoded: false)) } ?? NSWorkspace.shared.icon(for: .applicationBundle)
        icons[id] = icon
        return icon
    }
}
