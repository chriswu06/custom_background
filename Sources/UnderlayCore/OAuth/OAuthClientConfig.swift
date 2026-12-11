import Foundation

public enum ClientConfigError: Error, Equatable {
    case notDesktopClient
    case malformed
}

public struct OAuthClientConfig: Codable, Equatable, Sendable {
    public var clientID: String
    public var clientSecret: String
    public var authURI: URL
    public var tokenURI: URL

    public init(clientID: String, clientSecret: String, authURI: URL, tokenURI: URL) {
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.authURI = authURI
        self.tokenURI = tokenURI
    }

    private struct Installed: Decodable {
        let client_id: String
        let client_secret: String
        let auth_uri: URL
        let token_uri: URL
    }

    private struct Root: Decodable {
        let installed: Installed?
    }

    /// Parses Google's downloaded Desktop-app client JSON (`installed` key).
    public static func parse(_ data: Data) throws -> OAuthClientConfig {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClientConfigError.malformed
        }
        if object["installed"] == nil {
            throw object["web"] != nil ? ClientConfigError.notDesktopClient : ClientConfigError.malformed
        }
        guard let installed = (try? JSONDecoder().decode(Root.self, from: data))?.installed else {
            throw ClientConfigError.malformed
        }
        return OAuthClientConfig(
            clientID: installed.client_id,
            clientSecret: installed.client_secret,
            authURI: installed.auth_uri,
            tokenURI: installed.token_uri
        )
    }
}

public enum ClientConfigStore {
    static let fileName = "client_secret.json"

    public static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Underlay", isDirectory: true)
    }

    public static func importConfig(from source: URL, into dir: URL) throws -> OAuthClientConfig {
        let data = try Data(contentsOf: source)
        let config = try OAuthClientConfig.parse(data)
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent(fileName)
        let temp = dir.appendingPathComponent(".\(fileName).\(UUID().uuidString).tmp")
        guard fm.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            if fm.fileExists(atPath: target.path) {
                _ = try fm.replaceItemAt(target, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: target)
            }
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        } catch {
            try? fm.removeItem(at: temp)
            throw error
        }
        return config
    }

    public static func load(from dir: URL) throws -> OAuthClientConfig? {
        let url = dir.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try OAuthClientConfig.parse(Data(contentsOf: url))
    }
}
