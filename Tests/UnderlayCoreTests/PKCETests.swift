import Testing
@testable import UnderlayCore

@Test func challengeMatchesRFC7636Vector() {
    #expect(PKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
}

@Test func verifierAndStateAreBase64URLAndUnique() {
    let v = PKCE.makeVerifier()
    #expect(v.count == 43)
    #expect(v.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    #expect(PKCE.makeState() != PKCE.makeState())
    #expect(PKCE.makeState().count == 43)
}
