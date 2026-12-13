import Foundation
import Testing
@testable import UnderlayCore

private func body(_ r: URLRequest) -> String { String(decoding: r.httpBody ?? Data(), as: UTF8.self) }

private func fields(_ r: URLRequest) -> [String: String] {
    var out: [String: String] = [:]
    for pair in body(r).split(separator: "&") {
        let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
        out[kv[0]] = kv[1].removingPercentEncoding
    }
    return out
}

@Test func authorizationURLHasAllParameters() throws {
    let config = try OAuthClientConfig.parse(Fixtures.desktopClientJSON)
    let url = OAuthURLs.authorizationURL(config: config, redirectURI: "http://127.0.0.1:5555", challenge: "CHAL", state: "ST")
    let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)!
    #expect(url.absoluteString.hasPrefix(config.authURI.absoluteString + "?"))
    let items = Dictionary(uniqueKeysWithValues: comps.queryItems!.map { ($0.name, $0.value!) })
    #expect(comps.queryItems!.count == 9)
    #expect(items == [
        "client_id": config.clientID,
        "redirect_uri": "http://127.0.0.1:5555",
        "response_type": "code",
        "scope": "https://www.googleapis.com/auth/calendar https://www.googleapis.com/auth/tasks",
        "code_challenge": "CHAL",
        "code_challenge_method": "S256",
        "state": "ST",
        "access_type": "offline",
        "prompt": "consent",
    ])
}

@Test func codeExchangeIsFormEncodedPOST() throws {
    let config = try OAuthClientConfig.parse(Fixtures.desktopClientJSON)
    let r = OAuthURLs.codeExchangeRequest(config: config, code: "4/ab+c", redirectURI: "http://127.0.0.1:5555", verifier: "VER")
    #expect(r.httpMethod == "POST")
    #expect(r.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
    #expect(r.url == config.tokenURI)
    #expect(body(r).contains("code=4%2Fab%2Bc"))
    #expect(fields(r) == [
        "code": "4/ab+c",
        "client_id": config.clientID,
        "client_secret": config.clientSecret,
        "redirect_uri": "http://127.0.0.1:5555",
        "grant_type": "authorization_code",
        "code_verifier": "VER",
    ])
}

@Test func refreshRequestFields() throws {
    let config = try OAuthClientConfig.parse(Fixtures.desktopClientJSON)
    let r = OAuthURLs.refreshRequest(config: config, refreshToken: "RT")
    #expect(r.httpMethod == "POST")
    #expect(r.url == config.tokenURI)
    #expect(fields(r) == [
        "grant_type": "refresh_token",
        "refresh_token": "RT",
        "client_id": config.clientID,
        "client_secret": config.clientSecret,
    ])
}
