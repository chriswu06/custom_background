import Foundation

/// What the server printed: the port it listens on, and the last lines to show if it fails.
struct VSCodeServerOutput {
    static let limit = 12

    /// The server prints its address with the token in it.
    private let secret: String
    private(set) var port: Int?
    private var lines: [String] = []
    private var unfinished = Data()

    init(secret: String) { self.secret = secret }

    mutating func add(_ data: Data) {
        unfinished.append(data)
        while let end = unfinished.firstIndex(of: UInt8(ascii: "\n")) {
            add(line: unfinished[unfinished.startIndex..<end])
            unfinished = Data(unfinished[(end + 1)...])
        }
    }

    var lastLines: [String] { Array((lines + [readable(unfinished)].compactMap(\.self)).suffix(Self.limit)) }

    private mutating func add(line data: Data) {
        guard let line = readable(data) else { return }
        if port == nil, let match = line.firstMatch(of: /Web UI available at http:\/\/127\.0\.0\.1:(\d+)/) {
            port = Int(match.1)
        }
        lines = (lines + [line]).suffix(Self.limit)
    }

    /// Nil for an empty line and for the license note it prints at every start, in lines with a star.
    private func readable(_ data: Data) -> String? {
        let line = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return line.isEmpty || line.hasPrefix("*") ? nil : line.replacingOccurrences(of: secret, with: "…")
    }
}
