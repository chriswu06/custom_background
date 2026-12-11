import Foundation

private func parseRFC3339(_ s: String) -> Date? {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)
}

/// RFC 3339 with the numeric offset of `zone` (e.g. `-05:00`).
func formatRFC3339(_ date: Date, in zone: TimeZone) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    f.timeZone = zone
    return f.string(from: date)
}

extension JSONDecoder {
    /// Decodes Google's RFC 3339 timestamps, with or without fractional seconds.
    public static var google: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            guard let date = parseRFC3339(s) else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: decoder.codingPath, debugDescription: "Invalid RFC 3339 date: \(s)"))
            }
            return date
        }
        return d
    }
}

extension JSONEncoder {
    /// `EventDateTime` encodes its own timestamp, so no date strategy is needed here.
    public static var google: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.withoutEscapingSlashes]
        return e
    }
}
