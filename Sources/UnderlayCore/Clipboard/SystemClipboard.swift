import AppKit

/// A real clipboard.
public final class SystemClipboard: ClipboardBoard {
    private let board: NSPasteboard

    public init(_ board: NSPasteboard = .general) { self.board = board }

    /// Before macOS 15.4, and wherever the question is switched off, every app may read it.
    public var access: ClipboardAccess {
        guard #available(macOS 15.4, *) else { return .allowed }
        return switch board.accessBehavior {
        case .alwaysAllow: .allowed
        case .ask: .asks
        case .alwaysDeny: .refused
        case .default: board.name == .general ? .notAsked : .allowed
        @unknown default: .asks
        }
    }

    public var changeCount: Int { board.changeCount }

    public var types: [[String]] {
        let parts = (board.pasteboardItems ?? []).map { $0.types.map(\.rawValue) }
        // A mark may belong to none of them.
        let others = Set((board.types ?? []).map(\.rawValue)).subtracting(parts.joined())
        return others.isEmpty ? parts : parts + [others.sorted()]
    }

    public func data(part: Int, type: String) -> Data? {
        guard let items = board.pasteboardItems, items.indices.contains(part) else { return nil }
        return items[part].data(forType: .init(type))
    }

    public func write(_ content: ClipboardContent) {
        board.clearContents()
        board.writeObjects(content.parts.map { part in
            let item = NSPasteboardItem()
            for format in part.formats { item.setData(format.data, forType: .init(format.type)) }
            return item
        })
    }

    public func ask() {
        guard !ClipboardCapture.isMarked(self) else { return }
        if let type = board.types?.first { _ = board.data(forType: type) }
    }
}
