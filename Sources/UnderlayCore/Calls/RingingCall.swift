import Foundation

/// A call that macOS announces in FaceTime's alert, read from what the alert offers. Recorded 2026-12-14: FaceTime and Phone both
/// use it. While a call rings it offers Answer and Decline; during a phone call it stays, with Mute and End. A FaceTime call that is
/// answered moves into FaceTime's window, and the alert goes away.
public struct RingingCall: Equatable, Sendable {
    public enum Stage: Sendable { case ringing, talking }

    /// The alert's own buttons, by the names macOS gives them.
    public enum Button: String, CaseIterable, Sendable {
        case answer = "Answer", decline = "Decline", mute = "Mute", end = "End"
    }

    public let stage: Stage
    /// "FaceTime Video", "Phone" and the like.
    public let app: String
    /// The alert's text: who calls, and how.
    public let summary: String
    public let buttons: Set<Button>

    /// Nil if the alert offers none of the buttons, so there is nothing to answer or end.
    public init?(app: String, summary: String, buttonNames: [String]) {
        let buttons = Set(buttonNames.compactMap(Button.init(rawValue:)))
        if buttons.contains(.answer) || buttons.contains(.decline) {
            stage = .ringing
        } else if buttons.contains(.end) {
            stage = .talking
        } else {
            return nil
        }
        self.app = app.trimmingCharacters(in: .whitespacesAndNewlines)
        self.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        self.buttons = buttons
    }

    public var isVideo: Bool { app.localizedCaseInsensitiveContains("video") || summary.localizedCaseInsensitiveContains("video") }

    /// Who calls: the alert's first line, without the app's name, or a plain word if it says nothing more.
    public var caller: String {
        let parts = summary.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.caseInsensitiveCompare(app) != .orderedSame && !Self.generic.contains($0.lowercased()) }
        return parts.first ?? (stage == .ringing ? "Incoming call" : "On a call")
    }

    /// Words the alert may add that say nothing about who calls.
    private static let generic: Set<String> = ["facetime", "facetime video", "facetime audio", "phone", "incoming call", "incoming", "call",
                                               "video", "audio", "calling", "mobile", "iphone"]

    /// What the card says under the caller.
    public var note: String {
        switch stage {
        case .ringing: isVideo ? "FaceTime video call" : app == "Phone" ? "Phone call" : "\(app.isEmpty ? "Audio" : app) call"
        case .talking: "On the phone. The call’s own alert has the other controls."
        }
    }
}
