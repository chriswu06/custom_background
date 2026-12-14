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
    /// The file couldn't be read.
    case noFile
}

public protocol MessageSending: Sendable {
    /// Returns once Messages has taken the text, which doesn't mean yet that it was sent.
    func send(_ text: String, to chatGUID: String) async throws(MessageSendingError)
    /// A picture or any other file, as a message of its own.
    func send(_ file: URL, to chatGUID: String) async throws(MessageSendingError)
}

/// What can be attached to a message.
public enum MessageFile {
    /// Apple's limit for iMessage.
    static let largest = 100_000_000

    /// Why it can't be sent, or nil.
    public static func problem(_ file: URL) -> String? {
        guard let values = try? file.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey]), FileManager.default.isReadableFile(atPath: file.path) else {
            return "“\(file.lastPathComponent)” can’t be read."
        }
        if values.isDirectory == true { return "“\(file.lastPathComponent)” is a folder. Compress it in Finder first." }
        return (values.fileSize ?? 0) > largest ? "“\(file.lastPathComponent)” is larger than 100 MB, which Messages doesn’t send." : nil
    }
}

/// The event for `send "…" to chat id "…"` of the scripting dictionary of Messages. It takes a text or a file.
public enum MessagesAppEvents {
    public static let bundleID = "com.apple.MobileSMS"

    public static func send(_ text: String, to chatGUID: String, target: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        send(.init(string: text), to: chatGUID, target: target)
    }

    public static func send(_ file: URL, to chatGUID: String, target: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        send(.init(fileURL: file), to: chatGUID, target: target)
    }

    private static func send(_ content: NSAppleEventDescriptor, to chatGUID: String, target: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(eventClass: fourCharCode("icht"), eventID: fourCharCode("send"), targetDescriptor: target,
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        let chat = NSAppleEventDescriptor.record()
        chat.setDescriptor(.init(typeCode: fourCharCode("imct")), forKeyword: fourCharCode("want"))
        chat.setDescriptor(.null(), forKeyword: fourCharCode("from"))
        chat.setDescriptor(.init(enumCode: fourCharCode("ID  ")), forKeyword: fourCharCode("form"))
        chat.setDescriptor(.init(string: chatGUID), forKeyword: fourCharCode("seld"))
        event.setParam(content, forKeyword: fourCharCode("----"))
        if let specifier = chat.coerce(toDescriptorType: fourCharCode("obj ")) { event.setParam(specifier, forKeyword: fourCharCode("TO  ")) }
        return event
    }
}
