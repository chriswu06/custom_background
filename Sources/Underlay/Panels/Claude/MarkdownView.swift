import AppKit
import SwiftUI
import UnderlayCore

/// An answer: its text, with code blocks in boxes of their own.
struct MarkdownView: View {
    let text: String
    let openLink: (URL) -> Void

    private enum Piece {
        case prose([MarkdownBlock])
        case code(language: String, String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The pieces never move while an answer grows, so their place is their identity.
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                switch piece {
                case .prose(let blocks): ProseView(blocks: blocks, openLink: openLink)
                case .code(let language, let code): CodeBox(language: language, code: code)
                }
            }
        }
    }

    /// Text between two code blocks stays together, so that it can be selected in one go.
    private var pieces: [Piece] {
        MarkdownBlock.parse(text).reduce(into: []) { pieces, block in
            if case .code(let language, let code) = block {
                pieces.append(.code(language: language, code))
            } else if case .prose(let blocks) = pieces.last {
                pieces[pieces.count - 1] = .prose(blocks + [block])
            } else {
                pieces.append(.prose([block]))
            }
        }
    }
}

private struct CodeBox: View {
    let language: String
    let code: String
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "Code" : language).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(isCopied ? "Copied" : "Copy", action: copy).buttonStyle(.borderless).font(.caption)
                    .accessibilityLabel("Copy code")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            Divider()
            ScrollView(.horizontal) {
                Text(code)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize()
                    .padding(10)
            }
        }
        .background(.background.opacity(0.5), in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        isCopied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            isCopied = false
        }
    }
}

/// Formatted text that can be selected across paragraphs, which SwiftUI's can't.
private struct ProseView: NSViewRepresentable {
    let blocks: [MarkdownBlock]
    let openLink: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSTextView {
        // The older text system, which can be asked for the height right away.
        let storage = NSTextStorage(), layout = NSLayoutManager(), container = NSTextContainer()
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        container.lineFragmentPadding = 0
        container.widthTracksTextView = true
        let view = ProseTextView(frame: .zero, textContainer: container)
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.isVerticallyResizable = false
        view.linkTextAttributes = [.foregroundColor: NSColor.linkColor, .cursor: NSCursor.pointingHand]
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        context.coordinator.openLink = openLink
        guard context.coordinator.blocks != blocks else { return }
        context.coordinator.blocks = blocks
        let selection = view.selectedRange()
        view.textStorage?.setAttributedString(ProseStyle.text(blocks))
        if selection.length > 0, NSMaxRange(selection) <= view.textStorage?.length ?? 0 { view.setSelectedRange(selection) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0, let container = nsView.textContainer,
              let layout = nsView.layoutManager else { return nil }
        container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        return CGSize(width: width, height: ceil(layout.usedRect(for: container).height))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var blocks: [MarkdownBlock] = []
        var openLink: (URL) -> Void = { _ in }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            if let url = link as? URL { openLink(url) }
            return true
        }
    }
}

private final class ProseTextView: NSTextView {
    /// The conversation scrolls, not the paragraph.
    override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
}

@MainActor
private enum ProseStyle {
    private static let size = NSFont.systemFontSize
    private static let indent: CGFloat = 20

    static func text(_ blocks: [MarkdownBlock]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for (index, block) in blocks.enumerated() {
            if index > 0 { result.append(NSAttributedString(string: "\n")) }
            let start = result.length
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 2
            style.paragraphSpacing = index == blocks.count - 1 ? 0 : 8
            switch block {
            case .heading(let level, let text):
                style.paragraphSpacingBefore = index == 0 ? 0 : 6
                result.append(runs(text, size: size + [6, 4, 2][min(level, 3) - 1], isBold: true))
            case .paragraph(let text):
                result.append(runs(text))
            case .item(let depth, let marker, let text):
                style.firstLineHeadIndent = CGFloat(depth) * indent
                style.headIndent = CGFloat(depth + 1) * indent
                style.tabStops = [NSTextTab(textAlignment: .left, location: style.headIndent)]
                // A wide number pushes the text to the next of these.
                style.defaultTabInterval = indent / 2
                style.paragraphSpacing = index == blocks.count - 1 ? 0 : 4
                result.append(runs(marker + "\t", color: .secondaryLabelColor))
                result.append(runs(text))
            case .quote(let text):
                style.firstLineHeadIndent = indent
                style.headIndent = indent
                result.append(runs(text, color: .secondaryLabelColor))
            case .code(_, let code):
                result.append(NSAttributedString(string: code))
            }
            result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: start, length: result.length - start))
        }
        return result
    }

    private static func runs(_ text: String, size: CGFloat = size, isBold: Bool = false,
                             color: NSColor = .labelColor) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for run in InlineRun.parse(text) {
            let weight: NSFont.Weight = isBold || run.style.contains(.bold) ? .semibold : .regular
            var font = run.style.contains(.code) ? NSFont.monospacedSystemFont(ofSize: size - 1, weight: weight)
                : .systemFont(ofSize: size, weight: weight)
            if run.style.contains(.italic) {
                font = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic)),
                              size: font.pointSize) ?? font
            }
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            if run.style.contains(.code) { attributes[.backgroundColor] = NSColor.quaternaryLabelColor }
            if run.style.contains(.struck) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link {
                attributes[.link] = link
                // The words may say something else.
                attributes[.toolTip] = link.absoluteString
            }
            // A line break inside a block doesn't start a new paragraph.
            result.append(NSAttributedString(string: run.text.replacingOccurrences(of: "\n", with: "\u{2028}"), attributes: attributes))
        }
        return result
    }
}
