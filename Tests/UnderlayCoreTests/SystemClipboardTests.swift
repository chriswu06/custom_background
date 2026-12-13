import AppKit
import Testing
@testable import UnderlayCore

/// With clipboards of their own, never the one the user copies to.
@MainActor @Suite struct SystemClipboardTests {
    private final class Board {
        let system = NSPasteboard.withUniqueName()
        deinit { system.releaseGlobally() }
    }

    private let board = Board()

    private func taken() -> ClipboardCapture? {
        guard case .taken(let capture) = ClipboardCapture.take(from: SystemClipboard(board.system)) else { return nil }
        return capture
    }

    @Test func textInSeveralFormatsComesBackAsItWas() throws {
        let text = NSAttributedString(string: "bold", attributes: [.font: NSFont.boldSystemFont(ofSize: 12)])
        board.system.clearContents()
        board.system.writeObjects([text])
        let capture = try #require(taken())
        #expect(capture.kind == .text && capture.text == "bold")
        let other = Board()
        SystemClipboard(other.system).write(capture.content)
        let back = try #require(other.system.readObjects(forClasses: [NSAttributedString.self])?.first as? NSAttributedString)
        let font = back.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        #expect(back.string == "bold" && font?.fontDescriptor.symbolicTraits.contains(.bold) == true)
        #expect(other.system.string(forType: .string) == "bold")
    }

    @Test func pictures() throws {
        board.system.clearContents()
        board.system.writeObjects([try #require(NSImage(data: pngData(40)))])
        let capture = try #require(taken())
        #expect(capture.kind == .picture)
        SystemClipboard(board.system).write(try #require(capture.content.compacted()).restored())
        #expect(Set([NSPasteboard.PasteboardType.png, .tiff]).isSubset(of: Set(board.system.types ?? [])))
        #expect(NSImage(pasteboard: board.system) != nil)
    }

    @Test func files() throws {
        let urls = [URL(filePath: "/System/Library/CoreServices/Finder.app"), URL(filePath: "/tmp/a b.txt")]
        board.system.clearContents()
        board.system.writeObjects(urls as [NSURL])
        let capture = try #require(taken())
        #expect(capture.kind == .files && capture.paths.count == 2 && capture.paths[1].hasSuffix("/a b.txt"))
        SystemClipboard(board.system).write(capture.content)
        #expect((board.system.readObjects(forClasses: [NSURL.self]) as? [URL])?.count == 2)
    }

    @Test func addresses() throws {
        board.system.clearContents()
        board.system.writeObjects([try #require(NSURL(string: "https://example.com/a"))])
        #expect(taken()?.kind == .link && taken()?.text == "https://example.com/a")
    }

    /// The old way to write, which password managers may use.
    @Test func marksOfAnyKind() {
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        board.system.declareTypes([.string, concealed], owner: nil)
        board.system.setString("secret", forType: .string)
        #expect(ClipboardCapture.take(from: SystemClipboard(board.system)) == .leftOut(.marked))
        board.system.declareTypes([.string], owner: nil)
        board.system.setString("secret", forType: .string)
        #expect(!ClipboardCapture.isMarked(SystemClipboard(board.system)))
        board.system.addTypes([concealed], owner: nil)
        board.system.setString("", forType: concealed)
        #expect(ClipboardCapture.isMarked(SystemClipboard(board.system)))
    }

    @Test func onlyTheSharedOneNeedsAccess() { #expect(SystemClipboard(board.system).access == .allowed) }
}
