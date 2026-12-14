import Foundation
import Testing
@testable import UnderlayCore

@Test func aLabelInViewStaysWhereItIs() {
    #expect(BlockLabel.offset(top: 40, room: 80) == 0)
    #expect(BlockLabel.offset(top: 0, room: 80) == 0)
}

@Test func aLabelScrolledAwayMovesToTheTopOfWhatIsVisible() {
    // 06:30 to 09:00 in a grid that opens at 07:00.
    #expect(BlockLabel.offset(top: -14, room: 88) == 14)
}

@Test func aLabelNeverLeavesItsBlock() {
    #expect(BlockLabel.offset(top: -100, room: 88) == 88)
    #expect(BlockLabel.offset(top: -10, room: -5) == 0)
}
