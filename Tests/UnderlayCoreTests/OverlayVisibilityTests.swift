import Testing
@testable import UnderlayCore

struct OverlayVisibilityTests {
    @Test func cycleOrder() {
        #expect(OverlayVisibility.invisible.next == .translucent)
        #expect(OverlayVisibility.translucent.next == .front)
        #expect(OverlayVisibility.front.next == .invisible)
    }

    @Test func titles() {
        #expect(OverlayVisibility.allCases.map(\.title) == ["Invisible", "Translucent", "Front"])
    }

    @Test func theSliderOnlyAffectsTranslucent() {
        #expect(OverlayVisibility.front.effectiveOpacity(userOpacity: 0.1) == 1)
        #expect(OverlayVisibility.translucent.effectiveOpacity(userOpacity: 0.1) == 0.1)
    }

    @Test func pollsNetworkOnlyWhenVisible() {
        #expect(OverlayVisibility.invisible.pollsNetwork == false)
        #expect(OverlayVisibility.translucent.pollsNetwork)
        #expect(OverlayVisibility.front.pollsNetwork)
    }
}
