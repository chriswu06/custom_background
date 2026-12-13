import Foundation

/// Whether macOS lets Underlay read what other apps copied.
public enum ClipboardAccess: Equatable, Sendable {
    case allowed
    /// Reading makes macOS ask. Before the first time, Underlay isn't in the list in System Settings.
    case notAsked
    /// Reading makes macOS ask every time.
    case asks
    case refused
}

/// A clipboard. `data` is the only thing that reads content.
@MainActor
public protocol ClipboardBoard: AnyObject {
    /// Looking at it never makes macOS ask.
    var access: ClipboardAccess { get }
    /// Goes up whenever something new is there.
    var changeCount: Int { get }
    /// The types of each part.
    var types: [[String]] { get }
    func data(part: Int, type: String) -> Data?
    /// Replaces what is there.
    func write(_ content: ClipboardContent)
    /// Reads something, so that macOS asks. Returns after the answer.
    func ask()
}
