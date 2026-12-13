import SwiftUI
import UnderlayCore
import WebKit

struct VSCodeView: View {
    let model: VSCodeModel
    let overlay: OverlayState

    private static let terms = URL(string: "https://aka.ms/vscode-server-license")!
    private static let privacy = URL(string: "https://privacy.microsoft.com/en-US/privacystatement")!

    private var server: VSCodeServer { model.server }

    private var isRunning: Bool {
        if case .running = server.phase { true } else { false }
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "VS Code", overlay: overlay) {
                Group {
                    Button { model.openFolder() } label: { Image(systemName: "folder") }
                        .help("Open Folder…")
                        .accessibilityLabel("Open Folder…")
                    Button { model.reload() } label: { Image(systemName: "arrow.clockwise") }
                        .help("Reload")
                        .accessibilityLabel("Reload")
                }
                .disabled(!isRunning)
            }
            if isRunning, let notice = model.notice { noticeRow(notice) }
            if model.isDemo { VSCodeDemoPage(model: model) } else { content }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func noticeRow(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle").foregroundStyle(.secondary)
            Text(text).font(.callout).lineLimit(3).help(text)
            Spacer(minLength: 8)
            Button { model.notice = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("Dismiss")
                .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, PanelMetrics.sidePadding + 4)
        .padding(.vertical, 6)
        .background(.primary.opacity(0.08))
    }

    @ViewBuilder private var content: some View {
        switch server.phase {
        case .running(let address):
            VSCodeEditor(model: model, address: address).id(address.port)
        case .off:
            message("VS Code is not running", "Start it when you need it here.") {
                Button("Start VS Code") { model.start() }.buttonStyle(.borderedProminent)
            }
        case .missing:
            message("VS Code is not installed", "This panel shows your own VS Code. Download it, put it in Applications and come back here.") {
                Button("Get VS Code…") { model.openOutside(VSCodeApp.downloadPage) }.buttonStyle(.borderedProminent)
            }
        case .needsAgreement:
            agreement
        case .starting:
            waiting("Starting VS Code…", "This can take a moment.")
        case .downloading:
            waiting("Downloading VS Code’s server part…", "VS Code gets it from Microsoft. This can take a few minutes.")
        case .failed(let failure):
            failed(failure)
        }
    }

    // MARK: Pages

    private var agreement: some View {
        message("Use VS Code here?", """
            Underlay starts the VS Code on this Mac as a server that only this Mac can reach, and shows it in this panel. \
            First, VS Code downloads its server part from Microsoft, and later that part’s updates.
            """) {
            VStack(spacing: 14) {
                VStack(spacing: 4) {
                    Text("Microsoft has terms for the server part. If you click Agree, you accept them:").foregroundStyle(.secondary)
                    Button("Visual Studio Code Server License Terms") { model.openOutside(Self.terms) }.buttonStyle(.link)
                    Button("Microsoft Privacy Statement") { model.openOutside(Self.privacy) }.buttonStyle(.link)
                }
                HStack(spacing: 10) {
                    Button("Cancel") { server.decline() }
                    Button("Agree") { server.agree() }.buttonStyle(.borderedProminent)
                }
                .disabled(model.isForgetting)
            }
        }
    }

    private func waiting(_ title: String, _ text: String) -> some View {
        message(title, text) {
            VStack(spacing: 14) {
                ProgressView().controlSize(.small)
                Button("Cancel") { server.stop() }
            }
        }
    }

    private func failed(_ failure: VSCodeFailure) -> some View {
        message("VS Code stopped", failure.message) {
            VStack(spacing: 14) {
                Button("Try Again") { model.start() }.buttonStyle(.borderedProminent)
                if !failure.output.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Its last messages:").font(.caption).foregroundStyle(.secondary)
                        ViewThatFits(in: .vertical) {
                            outputText(failure)
                            ScrollView { outputText(failure) }.defaultScrollAnchor(.bottom)
                        }
                        .background(RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(0.06)))
                    }
                    .frame(maxWidth: 560, maxHeight: 160, alignment: .top)
                }
            }
        }
    }

    private func outputText(_ failure: VSCodeFailure) -> some View {
        Text(failure.output.joined(separator: "\n"))
            .font(.caption.monospaced())
            .multilineTextAlignment(.leading)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
    }

    private func message(_ title: String, _ text: String, @ViewBuilder controls: () -> some View) -> some View {
        VStack(spacing: 14) {
            Image(systemName: PanelID.vscode.symbolName).font(.system(size: 34)).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold))
            Text(text).foregroundStyle(.secondary).textSelection(.enabled).frame(maxWidth: 440)
                .fixedSize(horizontal: false, vertical: true)
            controls()
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct VSCodeEditor: NSViewRepresentable {
    let model: VSCodeModel
    let address: VSCodeAddress

    func makeNSView(context: Context) -> WKWebView { model.openPage(at: address) }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
