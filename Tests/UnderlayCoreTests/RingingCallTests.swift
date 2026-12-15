import Testing
@testable import UnderlayCore

struct RingingCallTests {
    @Test func aFaceTimeCallRingsWithAnswerAndDecline() throws {
        let call = try #require(RingingCall(app: "FaceTime Video", summary: "Sam Rivera, FaceTime Video", buttonNames: ["Answer", "Decline"]))
        #expect(call.stage == .ringing)
        #expect(call.caller == "Sam Rivera")
        #expect(call.isVideo)
        #expect(call.buttons == [.answer, .decline])
        #expect(call.note == "FaceTime video call")
    }

    @Test func aPhoneCallKeepsItsOtherButtonsOut() throws {
        let call = try #require(RingingCall(app: "Phone", summary: "Mobile, +1 (555) 010-2000", buttonNames: ["Remind Me Later", "Message", "Decline", "Answer"]))
        #expect(call.buttons == [.answer, .decline])
        #expect(call.caller == "+1 (555) 010-2000")
        #expect(!call.isVideo)
        #expect(call.note == "Phone call")
    }

    @Test func duringAPhoneCallTheAlertOffersMuteAndEnd() throws {
        let call = try #require(RingingCall(app: "Phone", summary: "Sam Rivera, 0:12", buttonNames: ["Keypad", "Audio", "Mute", "Hold", "End"]))
        #expect(call.stage == .talking)
        #expect(call.buttons == [.mute, .end])
        #expect(call.caller == "Sam Rivera")
    }

    @Test func anAlertWithoutTheseButtonsIsNoCall() {
        #expect(RingingCall(app: "FaceTime", summary: "Missed call", buttonNames: ["Close"]) == nil)
    }

    @Test func withoutANameItSaysWhatHappens() throws {
        #expect(try #require(RingingCall(app: "Phone", summary: "Phone, Incoming call", buttonNames: ["Answer"])).caller == "Incoming call")
        #expect(try #require(RingingCall(app: "Phone", summary: "", buttonNames: ["End"])).caller == "On a call")
    }
}
