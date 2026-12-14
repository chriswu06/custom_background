import AppKit
import UnderlayCore

/// The Messages app, which sends what is written here.
struct MessagesApp: MessageSending {
    static func open(hidden: Bool = false) async throws(MessageSendingError) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: MessagesAppEvents.bundleID) else { throw .notAvailable }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = !hidden
        configuration.hides = hidden
        let isOpen = await withCheckedContinuation { done in
            NSWorkspace.shared.openApplication(at: app, configuration: configuration) { _, error in done.resume(returning: error == nil) }
        }
        if !isOpen { throw .notAvailable }
    }

    func send(_ text: String, to chatGUID: String) async throws(MessageSendingError) {
        try await send { MessagesAppEvents.send(text, to: chatGUID, target: $0) }
    }

    /// Messages and its helpers may read few folders, and otherwise the file fails with "Not Delivered". The only one they share is their own,
    /// which Full Disk Access opens for Underlay. Messages goes on using this copy for the conversation, so it stays.
    func send(_ file: URL, to chatGUID: String) async throws(MessageSendingError) {
        let folder = URL.homeDirectory.appending(path: "Library/Messages/Attachments/Underlay/\(UUID().uuidString)"), copy = folder.appending(path: file.lastPathComponent)
        let isCopied = await Task.detached {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: file.resolvingSymlinksInPath(), to: copy)
                return true
            } catch { return false }
        }.value
        guard isCopied else {
            try? FileManager.default.removeItem(at: folder)
            throw .noFile
        }
        do throws(MessageSendingError) { try await send { MessagesAppEvents.send(copy, to: chatGUID, target: $0) } } catch {
            if error != .noAnswer { try? FileManager.default.removeItem(at: folder) }
            throw error
        }
    }

    private func send(_ event: @escaping @Sendable (NSAppleEventDescriptor) -> NSAppleEventDescriptor) async throws(MessageSendingError) {
        if NSRunningApplication.runningApplications(withBundleIdentifier: MessagesAppEvents.bundleID).isEmpty { try await Self.open(hidden: true) }
        // macOS asks the user the first time, and the answer can take a while, so this waits on a thread of its own.
        let result = await withCheckedContinuation { (done: CheckedContinuation<Result<Void, MessageSendingError>, Never>) in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: Self.deliver(event)) }
        }
        try result.get()
    }

    private static func deliver(_ event: (NSAppleEventDescriptor) -> NSAppleEventDescriptor) -> Result<Void, MessageSendingError> {
        let target = NSAppleEventDescriptor(bundleIdentifier: MessagesAppEvents.bundleID)
        switch Int(AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, true)) {
        case Int(noErr): break
        case Int(procNotFound): return .failure(.notAvailable)
        default: return .failure(.notPermitted)
        }
        do {
            let reply = try event(target).sendEvent(options: [.waitForReply, .neverInteract], timeout: 30)
            let code = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0
            return code == 0 ? .success(()) : .failure(failure(Int(code)))
        } catch {
            return .failure(failure((error as NSError).code))
        }
    }

    private static func failure(_ code: Int) -> MessageSendingError {
        switch code {
        case errAEEventNotPermitted: .notPermitted
        case Int(procNotFound): .notAvailable
        // It ended or went silent after it got the text.
        case errAETimeout, Int(connectionInvalid): .noAnswer
        default: .refused(code)
        }
    }
}

extension MessageSendingError {
    var advice: String {
        switch self {
        case .notPermitted: "Not sent. macOS doesn’t let Underlay send through Messages. Allow it in System Settings → Privacy & Security → Automation."
        case .notAvailable: "Not sent. The Messages app couldn’t be opened."
        case .refused(let code): "Not sent. Messages refused it (error \(code)). Try it in Messages."
        case .noFile: "Not sent. Underlay couldn’t read the file or hand it to Messages. It needs Full Disk Access for this."
        case .noAnswer: "Messages doesn’t answer. Look there before you send it again."
        }
    }
}
