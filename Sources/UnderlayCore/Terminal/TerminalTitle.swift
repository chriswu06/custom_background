import Foundation

/// A window title a program chose, as one short line. Nil if nothing is left.
public func shortTitle(_ text: String) -> String? {
    let visible = text.unicodeScalars.map { scalar -> Character in
        switch scalar.properties.generalCategory {
        // Those that reorder text could make the title read as something else.
        case .control, .format, .lineSeparator, .paragraphSeparator: " "
        default: Character(scalar)
        }
    }
    let words = String(visible).split(separator: " ").joined(separator: " ")
    return words.isEmpty ? nil : String(words.prefix(200))
}

/// What to call a terminal's tab.
public func terminalTabTitle(title: String?, folder: URL?, home: String) -> String {
    if let title { return title }
    guard let folder else { return "Terminal" }
    let path = folder.standardizedFileURL.path
    if path == URL(filePath: home).standardizedFileURL.path { return "~" }
    return path == "/" ? path : folder.lastPathComponent
}
