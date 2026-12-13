import Foundation

public enum OAuthURLs {
    public static let calendarScope = "https://www.googleapis.com/auth/calendar"
    public static let tasksScope = "https://www.googleapis.com/auth/tasks"

    public static func authorizationURL(config: OAuthClientConfig, redirectURI: String, challenge: String, state: String) -> URL {
        var comps = URLComponents(url: config.authURI, resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "\(calendarScope) \(tasksScope)"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
        ]
        return comps.url!
    }

    public static func codeExchangeRequest(config: OAuthClientConfig, code: String, redirectURI: String, verifier: String) -> URLRequest {
        formRequest(url: config.tokenURI, fields: [
            ("code", code),
            ("client_id", config.clientID),
            ("client_secret", config.clientSecret),
            ("redirect_uri", redirectURI),
            ("grant_type", "authorization_code"),
            ("code_verifier", verifier),
        ])
    }

    public static func refreshRequest(config: OAuthClientConfig, refreshToken: String) -> URLRequest {
        formRequest(url: config.tokenURI, fields: [
            ("grant_type", "refresh_token"),
            ("refresh_token", refreshToken),
            ("client_id", config.clientID),
            ("client_secret", config.clientSecret),
        ])
    }

    private static let formAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    private static func formRequest(url: URL, fields: [(String, String)]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = fields.map { name, value in
            let encoded = value.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? value
            return "\(name)=\(encoded)"
        }.joined(separator: "&")
        request.httpBody = Data(body.utf8)
        return request
    }
}
