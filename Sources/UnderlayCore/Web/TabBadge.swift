import Foundation

/// What a panel's tab says about things not read yet.
public enum TabBadge: Equatable, Sendable {
    case none
    /// Something, but not how much.
    case dot
    case count(Int)

    /// Empty for the dot, nil for nothing.
    public var text: String? {
        switch self {
        case .none: nil
        case .dot: ""
        case .count(let count): count > 99 ? "99+" : count > 0 ? "\(count)" : nil
        }
    }
}

/// The unread mails in the inbox, from the Atom feed Gmail has for each account, or nil if this isn't one.
public func gmailUnread(feed: String) -> TabBadge? {
    guard let match = feed.firstMatch(of: /<fullcount>(\d{1,9})<\/fullcount>/), let count = Int(match.1) else { return nil }
    return count > 0 ? .count(count) : TabBadge.none
}

/// The same from the title of Gmail's page, such as "Inbox (3) - me@example.com - Gmail", or nil unless the inbox is open.
public func gmailUnread(title: String, address: URL?) -> TabBadge? {
    guard let place = address?.fragment() ?? Optional(""), place.isEmpty || place == "inbox" else { return nil }
    guard let match = title.firstMatch(of: #/^[^()]*\((\d{1,3}(?:[.,]?\d{3})*)\) - /#) else { return title.contains(" - ") ? TabBadge.none : nil }
    return Int(match.1.filter(\.isNumber)).map(TabBadge.count)
}

/// From the title of Slack's page: "general (Channel) - Acme - 2 new items - Slack", with "!" or "*" in front if
/// something is unread.
public func slackUnread(title: String) -> TabBadge {
    if let match = title.firstMatch(of: #/ - (\d{1,6}) new items? - Slack$/#), let count = Int(match.1) { return .count(count) }
    if let match = title.firstMatch(of: #/^\((\d{1,6})\) /#), let count = Int(match.1) { return .count(count) }
    return title.hasPrefix("* ") || title.hasPrefix("! ") ? .dot : .none
}
