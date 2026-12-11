import Testing
@testable import UnderlayCore

struct OverlayVisibilityTests {
    @Test func cycleOrder() {
        #expect(OverlayVisibility.hidden.next == .desktop)
        #expect(OverlayVisibility.desktop.next == .front)
        #expect(OverlayVisibility.front.next == .hidden)
    }

    @Test func frontOpacityFloor() {
        #expect(OverlayVisibility.front.effectiveOpacity(userOpacity: 0.6) == 0.95)
        #expect(OverlayVisibility.front.effectiveOpacity(userOpacity: 0.98) == 0.98)
        #expect(OverlayVisibility.desktop.effectiveOpacity(userOpacity: 0.6) == 0.6)
    }

    @Test func pollsNetworkOnlyWhenNotHidden() {
        #expect(OverlayVisibility.hidden.pollsNetwork == false)
        #expect(OverlayVisibility.desktop.pollsNetwork)
        #expect(OverlayVisibility.front.pollsNetwork)
    }
}
