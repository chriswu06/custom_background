import Testing
@testable import UnderlayCore

@Test func parsesHex() {
    #expect(hexToRGB("#a4bdfc")! == (164.0/255, 189.0/255, 252.0/255))
    #expect(hexToRGB("zz") == nil)
}
