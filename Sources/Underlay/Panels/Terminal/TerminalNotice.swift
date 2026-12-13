import SwiftUI
import UnderlayCore

/// Over the terminals when there is none, or the shell in the selected tab failed to start.
struct TerminalNotice: View {
    let tabs: TerminalTabs

    var body: some View {
        if let tab = tabs.selected {
            if let failure = tab.failure {
                card {
                    Text("The shell ended right away (\(failure.reason)).").font(.headline)
                    Text("The terminal may say why. Often it is something in the shell’s startup files.").foregroundStyle(.secondary)
                    HStack {
                        Button("Close Tab") { tabs.close(tab) }
                        Button("Start Again") { tabs.startAgain() }.buttonStyle(.borderedProminent)
                    }
                }
            }
        } else {
            card {
                Text("No open tabs").font(.headline)
                Button("New Tab") { tabs.open() }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 10, content: content)
            .multilineTextAlignment(.center)
            .padding(20)
            .frame(width: 360)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
