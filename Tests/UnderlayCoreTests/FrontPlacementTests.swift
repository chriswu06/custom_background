import CoreGraphics
import Testing
@testable import UnderlayCore

struct FrontPlacementTests {
    private let primary = CGRect(x: 0, y: 0, width: 1440, height: 875)
    private let right = CGRect(x: 1440, y: -200, width: 2560, height: 1415)

    @Test func theWholeScreenIsTheUsersOwnFrame() {
        let saved = CGRect(x: 100, y: 80, width: 900, height: 600)
        #expect(frontFrame(.whole, saved: saved, screens: [primary]) == panelFrame(saved: saved, screens: [primary]))
        #expect(frontFrame(.whole, saved: nil, screens: [primary]) == panelFrame(saved: nil, screens: [primary]))
    }

    @Test func aHalfIsThatHalfOfTheScreenTheWindowIsOn() {
        let saved = CGRect(x: 100, y: 80, width: 900, height: 600)
        #expect(frontFrame(.leftHalf, saved: saved, screens: [primary, right]) == CGRect(x: 0, y: 0, width: 720, height: 875))
        #expect(frontFrame(.rightHalf, saved: saved, screens: [primary, right]) == CGRect(x: 720, y: 0, width: 720, height: 875))
        let onRight = CGRect(x: 2000, y: 0, width: 900, height: 600)
        #expect(frontFrame(.leftHalf, saved: onRight, screens: [primary, right]) == CGRect(x: 1440, y: -200, width: 1280, height: 1415))
        #expect(frontFrame(.rightHalf, saved: onRight, screens: [primary, right]) == CGRect(x: 2720, y: -200, width: 1280, height: 1415))
    }

    @Test func withoutASavedFrameAHalfIsOnThePrimaryScreen() {
        #expect(frontFrame(.rightHalf, saved: nil, screens: [primary, right]) == CGRect(x: 720, y: 0, width: 720, height: 875))
    }

    @Test func anOddWidthLeavesNoGapAndNoOverlap() {
        let odd = CGRect(x: 0, y: 0, width: 1511, height: 900)
        let left = frontFrame(.leftHalf, saved: nil, screens: [odd]), right = frontFrame(.rightHalf, saved: nil, screens: [odd])
        #expect(left.maxX == right.minX)
        #expect(left.width + right.width == 1511)
        #expect(left.width == left.width.rounded() && right.minX == right.minX.rounded())
    }

    @Test func isSavedAndTheWholeScreenAtFirst() {
        let suite = freshSuite()
        #expect(AppSettings(defaults: suite).frontPlacement == .whole)
        AppSettings(defaults: suite).frontPlacement = .rightHalf
        #expect(AppSettings(defaults: suite).frontPlacement == .rightHalf)
        suite.set("somewhere", forKey: "frontPlacement")
        #expect(AppSettings(defaults: suite).frontPlacement == .whole)
    }

    @Test func theShortcutSwitchesBetweenTheWholeScreenAndTheHalfChosenInSettings() {
        #expect(FrontPlacement.whole.switched(half: .rightHalf) == .rightHalf)
        #expect(FrontPlacement.whole.switched(half: .leftHalf) == .leftHalf)
        #expect(FrontPlacement.leftHalf.switched(half: .rightHalf) == .whole)
        #expect(FrontPlacement.rightHalf.switched(half: .leftHalf) == .whole)
    }

    @Test func theHalfIsTheOneChosenLastAndTheLeftAtFirst() {
        let suite = freshSuite()
        #expect(AppSettings(defaults: suite).frontHalf == .leftHalf)
        AppSettings(defaults: suite).frontPlacement = .rightHalf
        #expect(AppSettings(defaults: suite).frontHalf == .rightHalf)
        AppSettings(defaults: suite).frontPlacement = .whole
        #expect(AppSettings(defaults: suite).frontHalf == .rightHalf)
        AppSettings(defaults: suite).frontPlacement = .leftHalf
        #expect(AppSettings(defaults: suite).frontHalf == .leftHalf)
    }
}
