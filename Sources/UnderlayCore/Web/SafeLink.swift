import Foundation

extension URL {
    /// Whether a link that someone else wrote may be opened. Others could start a program, connect to a server or change a setting.
    public var isSafeLink: Bool { ["http", "https", "mailto", "tel"].contains(scheme?.lowercased() ?? "") }
}
