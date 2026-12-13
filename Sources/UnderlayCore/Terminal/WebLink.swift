import Foundation

/// The address to open for a link in a program's output, which can be anything. Only web pages: a file
/// or another app's address could do harm.
public func webLink(_ text: String) -> URL? {
    guard !text.unicodeScalars.contains(where: { $0.value <= 0x20 || $0.value == 0x7f }),
          let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
          let host = url.host(), !host.isEmpty else { return nil }
    return url
}
