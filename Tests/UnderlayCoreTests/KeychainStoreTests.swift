import Foundation
import Testing
@testable import UnderlayCore

@Test func keychainRoundTrip() throws {
    let s = KeychainRefreshTokenStore(service: "local.underlay.tests.\(UUID())")
    defer { try? s.delete() }

    #expect(try s.load() == nil)
    try s.save("r1")
    try s.save("r2")
    #expect(try s.load() == "r2")
    try s.delete()
    #expect(try s.load() == nil)
    try s.delete() // deleting a missing item is not an error
}
