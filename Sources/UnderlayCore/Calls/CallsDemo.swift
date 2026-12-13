import Foundation

/// Made-up calls. The real history is left alone.
public actor DemoCalls: CallsSource {
    private var all: [Call]
    private var readingError: AppleDatabaseError?
    private var changes = 1

    public init(now: Date) {
        let sam = "+15550100123", lena = "+491512345678", ola = "ola@example.com"
        let examples: [(minutes: Double, kind: Call.Kind, outcome: Call.Outcome, duration: Double, people: [String], name: String?)] = [
            (25, .phone, .missed, 0, [sam], nil), (31, .phone, .missed, 0, [sam], nil),
            (140, .faceTimeVideo, .incoming, 1845, [lena], nil), (200, .phone, .answeredElsewhere, 0, ["+15550100177"], "Harbor Office"),
            (1500, .faceTimeAudio, .outgoing, 312, [ola], nil), (1900, .phone, .cancelled, 0, [sam], nil),
            (4400, .faceTimeVideo, .incoming, 4210, [sam, lena, ola], nil), (5900, .phone, .missed, 0, [], nil), (9000, .phone, .outgoing, 64, ["+15550100188"], nil),
        ]
        all = examples.enumerated().map { index, example in
            Call(id: "demo-\(index)", row: 100 - index, kind: example.kind, outcome: example.outcome, date: now.addingTimeInterval(-60 * example.minutes),
                 duration: example.duration, people: example.people, callerName: example.name, isFiltered: false, isSeen: true)
        }
    }

    public func version() throws(AppleDatabaseError) -> Int {
        if let readingError { throw readingError }
        return changes
    }

    public func calls(limit: Int) throws(AppleDatabaseError) -> [Call] { Array(all.prefix(limit)) }
    public func newest() throws(AppleDatabaseError) -> Int { 100 }
    public func calls(after row: Int) throws(AppleDatabaseError) -> [Call] { [] }

    public func fail(_ error: AppleDatabaseError?) { readingError = error; changes += 1 }
}
