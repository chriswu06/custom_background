import Foundation
import Testing
@testable import UnderlayCore

@Suite struct CallProgressTests {
    private let start = Date(timeIntervalSince1970: 1000)
    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
    private func call() -> CallProgress { CallProgress(title: "Sam", kind: .faceTimeVideo, now: start) }
    private let nothing = CallProgress.Sound(isRinging: false, isTalking: false), ringing = CallProgress.Sound(isRinging: true, isTalking: false)
    private let both = CallProgress.Sound(isRinging: true, isTalking: true), talking = CallProgress.Sound(isRinging: false, isTalking: true)

    /// The times are those of a real call on 2026-12-13.
    @Test func aCall() {
        var call = call()
        call.hear(nothing, now: at(3.5))
        #expect(call.phase == .asking && !call.isPlaced)
        call.hear(ringing, now: at(4.1))
        #expect(call.phase == .calling && call.isPlaced)
        call.hear(both, now: at(10.5))
        #expect(call.phase == .calling)
        call.hear(talking, now: at(14.3))
        #expect(call.phase == .connected(at(14.3)))
        call.hear(talking, now: at(77))
        call.hear(nothing, now: at(78))
        #expect(call.isPlaced) // a pause in the sound
        call.hear(ringing, now: at(78.6)) // the tone at the end
        call.hear(nothing, now: at(82))
        guard case .ended(let length?) = call.phase else { return #expect(Bool(false)) }
        #expect(length > 60 && length < 66 && !call.isOver(now: at(83)) && call.isOver(now: at(83.6)))
    }

    @Test func nobodyAnswers() {
        var call = call()
        call.hear(ringing, now: at(4))
        call.hear(nothing, now: at(5.5))
        #expect(call.phase == .calling) // between two rings
        call.hear(nothing, now: at(7))
        #expect(call.phase == .ended(nil) && !call.isPlaced)
    }

    @Test func theAppEndingTheCallEndsItAtOnce() {
        var call = call()
        call.hear(ringing, now: at(4))
        call.hear(talking, now: at(10))
        call.end(now: at(70))
        #expect(call.phase == .ended(60) && call.isOver(now: at(71.6)))
        call.end(now: at(80)) // only once
        #expect(call.phase == .ended(60))

        // A call that fails before anything is heard.
        var failed = self.call()
        failed.end(now: at(5))
        #expect(failed.phase == .ended(nil) && failed.isOver(now: at(6.6)))
    }

    @Test func theUserDecidesOtherwise() {
        var call = call()
        call.hear(nothing, now: at(119))
        #expect(!call.isOver(now: at(119)) && call.isOver(now: at(121)))
    }
}
