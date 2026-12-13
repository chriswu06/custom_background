/// The title Claude Code gives its terminal, without the sign in front, which moves while it works. Nil if it
/// says no more than the program's name.
public func sessionTabTitle(_ title: String?) -> String? {
    guard let title else { return nil }
    let text = String(title.drop { !$0.isLetter && !$0.isNumber })
    return text.isEmpty || text == "Claude Code" || text == "claude" ? nil : text
}
