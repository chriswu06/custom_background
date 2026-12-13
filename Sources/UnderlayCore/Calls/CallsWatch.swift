import Foundation
import Observation

/// Announces each missed call once, a few seconds after it ended, since a call that was taken on another device can be
/// in the history as missed at first.
@MainActor @Observable
public final class CallsWatch {
    /// Why there are no alerts.
    public private(set) var problem: AppleDatabaseError?

    @ObservationIgnored private let source: any CallsSource
    @ObservationIgnored private let names: () -> ContactNames
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let post: (Notice) -> Void
    @ObservationIgnored private var loop: Task<Void, Never>?

    @ObservationIgnored private var started: Date?
    /// Everything up to here was decided.
    @ObservationIgnored private var row = 0
    @ObservationIgnored private var firstSeen: [Int: Date] = [:]

    static let patience: TimeInterval = 6
    private static let hasWorked = "calls.alertsHaveWorked"

    public init(source: any CallsSource, names: @escaping () -> ContactNames, defaults: UserDefaults,
                now: @escaping () -> Date = { .now }, post: @escaping (Notice) -> Void) {
        self.source = source
        self.names = names
        self.defaults = defaults
        self.now = now
        self.post = post
    }

    public func run() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(for: .seconds(3), tolerance: .seconds(1))
            }
        }
    }

    public func stop() {
        loop?.cancel()
        loop = nil
    }

    func check() async {
        do throws(AppleDatabaseError) {
            if started == nil {
                row = try await source.newest()
                started = now()
            } else {
                decide(try await source.calls(after: row))
            }
            problem = nil
            defaults.set(true, forKey: Self.hasWorked)
        } catch {
            guard error != .failed, problem != error else { return }
            let isNews = problem == nil && defaults.bool(forKey: Self.hasWorked)
            problem = error
            if isNews {
                defaults.set(false, forKey: Self.hasWorked)
                post(Notice(id: "calls/problem", kind: .calls, title: "Missed call alerts have stopped", body: error.callsAdvice, date: now(), target: .panel(.calls, item: nil)))
            }
        }
    }

    /// `calls` are in the order they were added.
    private func decide(_ calls: [Call]) {
        for call in calls where firstSeen[call.row] == nil { firstSeen[call.row] = now() }
        for call in calls {
            // Those after it came later, so that each is decided once.
            guard let seen = firstSeen[call.row], now().timeIntervalSince(seen) >= Self.patience else { return }
            firstSeen[call.row] = nil
            row = call.row
            guard call.outcome == .missed, !call.isSeen, !call.isFiltered, call.date >= started! else { continue }
            post(Notice(id: "calls/\(call.id)", kind: .calls, title: call.title(names()), body: "Missed \(call.kind.title)", date: call.date, target: .panel(.calls, item: nil)))
        }
    }
}

extension Call.Kind {
    /// In the middle of a sentence.
    public var title: String {
        switch self {
        case .phone: "phone call"
        case .faceTimeAudio: "FaceTime audio call"
        case .faceTimeVideo: "FaceTime video call"
        }
    }
}

extension AppleDatabaseError {
    public var callsAdvice: String {
        switch self {
        case .notPermitted: advice
        case .missing: "There is no call history on this Mac yet."
        case .unknownFormat: "Underlay can’t read the call history. A macOS update may have changed how it is kept."
        case .failed: "Underlay can’t read the call history right now."
        }
    }
}
