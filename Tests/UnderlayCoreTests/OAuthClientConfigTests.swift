import Foundation
import Testing
@testable import UnderlayCore

private func tempDir() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("underlay-test-\(UUID().uuidString)")
}

@Test func parsesInstalledConfig() throws {
    let c = try OAuthClientConfig.parse(Fixtures.desktopClientJSON)
    #expect(c.clientID == "1234-abc.apps.googleusercontent.com")
    #expect(c.clientSecret == "GOCSPX-secret")
    #expect(c.authURI.absoluteString == "https://accounts.google.com/o/oauth2/auth")
    #expect(c.tokenURI.absoluteString == "https://oauth2.googleapis.com/token")
}

@Test func rejectsWebClient() {
    #expect(throws: ClientConfigError.notDesktopClient) { try OAuthClientConfig.parse(Fixtures.webClientJSON) }
}

@Test func rejectsMalformed() {
    #expect(throws: ClientConfigError.malformed) { try OAuthClientConfig.parse(Data("nope".utf8)) }
    #expect(throws: ClientConfigError.malformed) { try OAuthClientConfig.parse(Data(#"{"installed":{"client_id":"x"}}"#.utf8)) }
}

@Test func importWritesFileWith0600() throws {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let src = FileManager.default.temporaryDirectory.appendingPathComponent("src-\(UUID().uuidString).json")
    try Fixtures.desktopClientJSON.write(to: src)
    defer { try? FileManager.default.removeItem(at: src) }

    let config = try ClientConfigStore.importConfig(from: src, into: dir)
    let attrs = try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent("client_secret.json").path)
    #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    #expect(try ClientConfigStore.load(from: dir) == config)
}

@Test func loadReturnsNilWhenMissing() throws {
    #expect(try ClientConfigStore.load(from: tempDir()) == nil)
}
