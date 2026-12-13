import Foundation

public enum MessageSendingError: Error, Equatable, Sendable {
    /// The user doesn't let Underlay control Messages.
    case notPermitted
    /// Messages isn't there or didn't start.
    case notAvailable
    /// Messages refused, with its number for the reason.
    case refused(Int)
    /// No answer. It may have been sent.
    case noAnswer
}

public protocol MessageSending: Sendable {
    /// Returns once Messages has taken the text, which doesn't mean yet that it was sent.
    func send(_ text: String, to chatGUID: String) async throws(MessageSendingError)
}

/// The event for `send "…" to chat id "…"` of the scripting dictionary of Messages.
public enum MessagesAppEvents {
    public static let bundleID = "com.apple.MobileSMS"

    public static func send(_ text: String, to chatGUID: String, target: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(eventClass: fourCharCode("icht"), eventID: fourCharCode("send"), targetDescriptor: target,
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        let chat = NSAppleEventDescriptor.record()
        chat.setDescriptor(.init(typeCode: fourCharCode("imct")), forKeyword: fourCharCode("want"))
        chat.setDescriptor(.null(), forKeyword: fourCharCode("from"))
        chat.setDescriptor(.init(enumCode: fourCharCode("ID  ")), forKeyword: fourCharCode("form"))
        chat.setDescriptor(.init(string: chatGUID), forKeyword: fourCharCode("seld"))
        event.setParam(.init(string: text), forKeyword: fourCharCode("----"))
        if let specifier = chat.coerce(toDescriptorType: fourCharCode("obj ")) { event.setParam(specifier, forKeyword: fourCharCode("TO  ")) }
        return event
    }
}
