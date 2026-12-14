import Foundation
import Testing
@testable import UnderlayCore

@Suite struct SafeLinkTests {
    @Test func onlyWebMailAndPhone() {
        for link in ["https://example.com", "HTTP://example.com", "mailto:a@example.com", "tel:5550100"] { #expect(URL(string: link)!.isSafeLink, "\(link)") }
        for link in ["file:///Applications/Calculator.app", "x-apple.systempreferences:com.apple.preference.security", "vscode://file/x", "ssh://host", "smb://host/share", "/tmp/x", "javascript:alert(1)"] {
            #expect(!URL(string: link)!.isSafeLink, "\(link)")
        }
    }

    @Test func invitationCantStartSomethingElse() {
        func event(_ link: String?, _ entry: String?) -> CalendarEvent {
            CalendarEvent(id: "a", start: EventDateTime(), end: EventDateTime(),
                          conferenceData: entry.map { ConferenceData(entryPoints: [.init(entryPointType: "video", uri: $0)]) }, hangoutLink: link)
        }
        #expect(event("file:///tmp/x.app", nil).meetURL == nil)
        #expect(event(nil, "smb://host/share").meetURL == nil)
        #expect(event("file:///tmp/x.app", "https://meet.google.com/a").meetURL?.host() == "meet.google.com")
    }
}
