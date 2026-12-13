import AppKit
import SwiftUI
import UnderlayCore

/// The list of sessions, and those that are open in a terminal here as tabs.
struct SessionsView: View {
    let model: ClaudeModel

    var body: some View {
        VStack(spacing: 0) {
            if !model.terminals.isEmpty { tabs }
            if let terminal = model.terminal(model.shownTerminal) {
                if let exit = terminal.exit { ended(terminal, exit) }
                TerminalHolder(session: terminal).id(terminal.id)
            } else {
                SessionListView(model: model)
            }
        }
    }

    private var tabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                SessionTab(title: "All Sessions", isShown: model.shownTerminal == nil, show: { model.show(nil) }, close: nil)
                ForEach(model.terminals) { terminal in
                    SessionTab(title: terminal.title, isShown: terminal.id == model.shownTerminal,
                               show: { model.show(terminal.id) }, close: { model.close(terminal) })
                        .help(abbreviated(terminal.folder))
                }
            }
            .padding(.horizontal, PanelMetrics.sidePadding)
        }
        .padding(.bottom, 6)
    }

    private func ended(_ terminal: SessionTerminal, _ exit: TerminalExit) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text("Claude Code ended (\(exit.reason)).")
            Spacer()
            Button("Close") { model.close(terminal) }
        }
        .padding(.horizontal, PanelMetrics.sidePadding)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.5))
    }
}

/// A folder's path with ~ for the home folder.
@MainActor private func abbreviated(_ folder: URL) -> String { (folder.path as NSString).abbreviatingWithTildeInPath }

private struct SessionTab: View {
    let title: String
    let isShown: Bool
    let show: () -> Void
    let close: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            Button(action: show) { Text(title).lineLimit(1).frame(maxWidth: 180) }
                .accessibilityAddTraits(isShown ? .isSelected : [])
            if let close {
                Button(action: close) { Image(systemName: "xmark").font(.caption2).foregroundStyle(.secondary) }
                    .help("Close")
                    .accessibilityLabel("Close \(title)")
            }
        }
        .buttonStyle(.plain)
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(.primary.opacity(isShown ? 0.12 : 0.04), in: .rect(cornerRadius: 6))
    }
}

/// Shows a terminal, and starts it once there is a size to start with.
private struct TerminalHolder: NSViewRepresentable {
    let session: SessionTerminal

    func makeNSView(context: Context) -> HolderView { HolderView(session: session) }
    func updateNSView(_ view: HolderView, context: Context) {}

    final class HolderView: NSView {
        private let session: SessionTerminal

        init(session: SessionTerminal) {
            self.session = session
            super.init(frame: .zero)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            guard window != nil, bounds.width > 1, bounds.height > 1 else { return }
            let view = session.terminal.view
            if view.superview !== self { addSubview(view) }
            view.frame = bounds
            session.start()
            if session.wantsFocus {
                session.wantsFocus = false
                session.terminal.focus()
            }
        }
    }
}

private struct SessionListView: View {
    let model: ClaudeModel

    private static let offered = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            newSession
            if let problem = model.list.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.secondary).font(.callout)
            }
            if let sessions = model.list.sessions {
                if sessions.isEmpty {
                    Text("No sessions").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 6) { ForEach(sessions) { SessionRow(session: $0, model: model) } }
                            .padding(.bottom, 12)
                    }
                }
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(model.list.problem == nil ? 1 : 0)
            }
        }
        .padding(.horizontal, PanelMetrics.sidePadding + 4)
    }

    private var newSession: some View {
        HStack(spacing: 6) {
            Button("New Session…", action: model.chooseFolder).help("Choose a folder and start Claude Code in it")
            let folders = model.offeredFolders.prefix(Self.offered)
            if !folders.isEmpty {
                Text("or in").foregroundStyle(.secondary).padding(.leading, 4)
                ForEach(Array(folders), id: \.self) { folder in
                    Button { model.startSession(in: folder) } label: {
                        Label(folder.lastPathComponent, systemImage: "folder").lineLimit(1)
                    }
                    .help("New session in \(abbreviated(folder))")
                    .accessibilityLabel("New session in \(folder.lastPathComponent)")
                }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct SessionRow: View {
    let session: ClaudeSession
    let model: ClaudeModel

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.name).fontWeight(.medium).lineLimit(1)
                if let folder = session.folder {
                    Text(abbreviated(folder)).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 2) {
                Text(session.state.title).foregroundStyle(session.state == .waiting ? .primary : .secondary)
                if let date = session.startedAt {
                    Text("Started \(date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .fixedSize()
            actions.frame(width: 124, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.primary.opacity(session.state == .waiting ? 0.08 : 0.04), in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .contain)
    }

    private var color: Color {
        switch session.state {
        case .waiting: .orange
        case .working: .green
        case .failed: .red
        case .idle, .finished: .secondary.opacity(0.5)
        }
    }

    @ViewBuilder private var actions: some View {
        let isHere = model.terminal(for: session) != nil
        if !isHere, session.opening == .elsewhere {
            Text("In another window").font(.callout).foregroundStyle(.secondary)
                .help("It runs in a window of another app"
                    + (session.folder.map { ", in \(abbreviated($0))," } ?? "") + " and can only be used there.")
        } else {
            HStack(spacing: 6) {
                if session.canStop {
                    Button("Stop") { model.stop(session) }
                        .disabled(model.list.stopping.contains(session.id))
                        .accessibilityLabel("Stop \(session.name)")
                }
                Button(isHere ? "Show" : "Open") { model.open(session) }
                    .accessibilityLabel("\(isHere ? "Show" : "Open") \(session.name)")
            }
        }
    }
}
