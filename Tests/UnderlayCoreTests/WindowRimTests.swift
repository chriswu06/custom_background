import Foundation
import Testing
@testable import UnderlayCore

@Suite struct WindowRimTests {
    private let widths: [Double] = [0, 40, 120, 300, 900, 1512, 2560, 5120]

    @Test func piecesKeepClearOfTheCorners() {
        for season in Season.allCases {
            for width in widths {
                for piece in WindowRim(season: season, width: width, corner: 16).pieces {
                    #expect(piece.x - piece.width / 2 >= 16 + 10)
                    #expect(piece.x + piece.width / 2 <= width - 16 - 10)
                }
            }
        }
    }

    @Test func piecesDontTouchEachOther() {
        for season in Season.allCases {
            for width in widths {
                let pieces = WindowRim(season: season, width: width, corner: 16).pieces
                for (left, right) in zip(pieces, pieces.dropFirst()) {
                    #expect(right.x - right.width / 2 - (left.x + left.width / 2) >= 8)
                }
            }
        }
    }

    @Test func theyAreFewAndSmall() {
        for season in Season.allCases {
            let pieces = WindowRim(season: season, width: 2560, corner: 16).pieces
            #expect(pieces.count >= 10 && pieces.count <= 2560 / 140)
            for piece in pieces { #expect(piece.height <= WindowRim.rise && piece.width <= 46) }
        }
    }

    @Test func theSameWidthGivesTheSameRim() {
        for season in Season.allCases {
            #expect(WindowRim(season: season, width: 1512, corner: 16).pieces == WindowRim(season: season, width: 1512, corner: 16).pieces)
        }
        #expect(WindowRim(season: .winter, width: 1512, corner: 16).pieces != WindowRim(season: .fall, width: 1512, corner: 16).pieces)
    }

    @Test func aNarrowWindowHasNone() {
        #expect(WindowRim(season: .winter, width: 60, corner: 16).pieces.isEmpty)
        #expect(!WindowRim(season: .spring, width: 120, corner: 16).pieces.isEmpty)
    }

    @Test func onlyLeavesAreTilted() {
        for season in Season.allCases where season != .fall {
            #expect(WindowRim(season: season, width: 1512, corner: 16).pieces.allSatisfy { $0.tilt == 0 })
        }
        #expect(WindowRim(season: .fall, width: 1512, corner: 16).pieces.contains { $0.tilt != 0 })
    }
}

@Suite struct DefaultTabOrderTests {
    @Test func theTabsStartInTheUsersOrder() {
        let ids = PanelList(order: [], disabled: [], built: Set(PanelID.allCases)).ids
        #expect(Array(ids.prefix(14)) == [.calendar, .messages, .terminal, .vscode, .spotify, .gmail, .claude, .browser, .drive, .github,
                                          .slack, .files, .apps, .notes])
        #expect(Set(ids) == Set(PanelID.allCases) && ids.count == PanelID.allCases.count)
    }

    @Test func aSortedOrderStillWins() {
        #expect(PanelList.completed([.notes, .calendar]).prefix(3) == [.notes, .calendar, .messages])
    }
}
