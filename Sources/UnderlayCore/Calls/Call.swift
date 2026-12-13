import Foundation

/// A call from the history.
public struct Call: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case phone, faceTimeAudio, faceTimeVideo }

    public enum Outcome: Equatable, Sendable {
        case incoming, outgoing, missed
        /// Taken on the iPhone, for example.
        case answeredElsewhere
        /// Nobody answered, or the user gave up.
        case cancelled
    }

    public let id: String
    let row: Int
    public let kind: Kind
    public let outcome: Outcome
    public let date: Date
    /// In seconds.
    public let duration: TimeInterval
    /// Phone numbers and email addresses. Several in a group call, none if the caller hid the number.
    public let people: [String]
    /// What the phone company or an app says about the caller.
    public let callerName: String?
    /// Silenced or blocked.
    public let isFiltered: Bool
    /// Looked at in Phone, here or on another device.
    public let isSeen: Bool

    public func title(_ names: ContactNames) -> String {
        guard let first = people.first else { return "No Caller ID" }
        if people.count == 1 { return names.name(for: first) ?? callerName ?? ContactNames.readable(first) }
        return people.map { address in names.name(for: address).map { $0.split(separator: " ").first.map(String.init) ?? $0 } ?? ContactNames.readable(address) }
            .formatted(.list(type: .and).locale(Locale(identifier: "en")))
    }
}

/// Calls with the same people in a row.
public struct CallGroup: Identifiable, Equatable, Sendable {
    /// Newest first. Never empty.
    public let calls: [Call]

    public var latest: Call { calls[0] }
    /// Stays the same while newer ones are added.
    public var id: String { calls[calls.count - 1].id }

    /// `calls` are newest first. A missed one never hides in a line with others.
    static func groups(_ calls: [Call]) -> [CallGroup] {
        var groups: [[Call]] = []
        for call in calls {
            if let last = groups.last?.last, last.people == call.people, last.kind == call.kind, (last.outcome == .missed) == (call.outcome == .missed) {
                groups[groups.count - 1].append(call)
            } else {
                groups.append([call])
            }
        }
        return groups.map(CallGroup.init)
    }
}

/// The link that makes macOS start a call.
public enum CallLink {
    public static func url(_ kind: Call.Kind, _ address: String) -> URL? {
        let isMail = address.contains("@")
        guard let target = isMail ? mail(address) : number(address) else { return nil }
        switch kind {
        case .phone: return isMail ? nil : URL(string: "tel:\(target)")
        case .faceTimeAudio: return URL(string: "facetime-audio:\(target)")
        case .faceTimeVideo: return URL(string: "facetime:\(target)")
        }
    }

    /// The digits of a phone number as people write it. Nil for anything else, such as the codes with * and # that change settings.
    public static func number(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.allSatisfy({ $0.isASCII && ($0.isNumber || "+()-./ ".contains($0)) || $0 == "\u{A0}" || $0 == "\u{2011}" }) else { return nil }
        let digits = text.filter(\.isNumber)
        guard (3...15).contains(digits.count), text.lastIndex(of: "+") ?? text.startIndex == text.startIndex else { return nil }
        return (text.hasPrefix("+") ? "+" : "") + digits
    }

    private static func mail(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.wholeMatch(of: /[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(\.[A-Za-z0-9\-]+)+/) != nil else { return nil }
        return text.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "@.-_")))
    }
}
