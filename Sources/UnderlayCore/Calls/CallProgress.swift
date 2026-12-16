import Foundation

/// How far a call is that was started here, judged by which of Apple's programs use the sound. macOS tells apps nothing about calls.
public struct CallProgress: Equatable, Sendable {
    /// What can be heard right now.
    public struct Sound: Equatable, Sendable {
        /// FaceTime or Phone itself plays something: it is ringing at the other end.
        public let isRinging: Bool
        /// The program that carries the voices is at work.
        public let isTalking: Bool

        public init(isRinging: Bool, isTalking: Bool) {
            self.isRinging = isRinging
            self.isTalking = isTalking
        }
    }

    public enum Phase: Equatable, Sendable {
        /// The app was opened. It may still ask the user whether to call.
        case asking
        case calling
        /// Since then.
        case connected(Date)
        /// After that many seconds, or nil if nobody answered.
        case ended(TimeInterval?)
    }

    public let title: String
    public let kind: Call.Kind
    public private(set) var phase = Phase.asking
    private var changed: Date
    private var lastSound: Date

    /// So long may the app ask. After that the user has decided otherwise.
    static let patience: TimeInterval = 120
    /// The sound pauses at times.
    static let silence: TimeInterval = 3
    /// How long the end of a call stays on screen: long enough to read "Ended · 3:12", and no longer, so that the list comes back at once.
    static let afterwards: TimeInterval = 1.5

    public init(title: String, kind: Call.Kind, now: Date) {
        self.title = title
        self.kind = kind
        changed = now
        lastSound = now
    }

    /// Whether there is a call going on.
    public var isPlaced: Bool {
        switch phase {
        case .calling, .connected: true
        case .asking, .ended: false
        }
    }

    public var isEnded: Bool { if case .ended = phase { true } else { false } }

    /// Whether there is nothing more to tell.
    public func isOver(now: Date) -> Bool {
        switch phase {
        case .asking: now.timeIntervalSince(changed) > Self.patience
        case .ended: now.timeIntervalSince(changed) > Self.afterwards
        case .calling, .connected: false
        }
    }

    public mutating func hear(_ sound: Sound, now: Date) {
        if sound.isRinging || sound.isTalking { lastSound = now }
        let isQuiet = now.timeIntervalSince(lastSound) >= Self.silence
        switch phase {
        case .asking where sound.isRinging || sound.isTalking: go(.calling, now)
        case .calling:
            // The ringing overlaps with the voices for a few seconds.
            if sound.isTalking, !sound.isRinging { go(.connected(now), now) } else if isQuiet { go(.ended(nil), now) }
        case .connected(let start) where isQuiet && !sound.isTalking: go(.ended(lastSound.timeIntervalSince(start)), now)
        case .asking, .connected, .ended: break
        }
    }

    /// The call is over by what the app shows rather than by its sound: its End button went away, or End was pressed here. Quicker than
    /// waiting for the sound to stop, and it also ends a call that failed before any sound was heard.
    public mutating func end(now: Date) {
        switch phase {
        case .asking, .calling: go(.ended(nil), now)
        case .connected(let start): go(.ended(now.timeIntervalSince(start)), now)
        case .ended: break
        }
    }

    private mutating func go(_ phase: Phase, _ now: Date) {
        self.phase = phase
        changed = now
    }
}
