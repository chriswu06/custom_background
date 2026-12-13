import Foundation

public enum SpotifyError: Error, Equatable, Sendable {
    /// There is no sign-in, or it ended.
    case signedOut
    /// Spotify doesn't know the client ID.
    case unknownClient
    /// The app's allowance is used up. Nothing may be asked before `until`.
    case quota(until: Date)
    /// Too many requests in a short time.
    case rateLimited(until: Date)
    /// Only Premium accounts can control music through the Web API.
    case premiumNeeded
    /// The account is not on the app's list of people, or the app's owner has no Premium.
    case notAllowed
    /// The sign-in is from before the app asked for this permission.
    case missingPermission
    /// The player can't do this now, or its device takes no commands.
    case refusedByPlayer
    /// Spotify isn't open anywhere.
    case noDevice
    case notFound
    case http(status: Int, message: String)

    /// What went wrong and what to do about it.
    public func message(now: Date = Date()) -> String {
        switch self {
        case .signedOut:
            "Your Spotify sign-in ended. Sign in again in Settings → Panels."
        case .unknownClient:
            "Spotify doesn't know this client ID. Check it in Settings → Panels."
        case .quota(let until):
            "Your Spotify app has used up its requests. It works again \(Self.time(until, now: now))."
        case .rateLimited(let until):
            "Spotify asks for a pause. Try again \(Self.time(until, now: now))."
        case .premiumNeeded:
            "Spotify lets other apps control music only with Premium. Playing on this Mac works without it, through the Spotify app."
        case .notAllowed:
            "Spotify refused. Most likely your account isn't on your Spotify app's user list, or its owner has no Premium. Check both at developer.spotify.com/dashboard."
        case .missingPermission:
            "Underlay's Spotify permission is missing something. Sign out and in again in Settings → Panels."
        case .refusedByPlayer:
            "Spotify can't do that right now. Some devices, ads and songs don't allow it."
        case .noDevice:
            "Spotify isn't playing anywhere. Open it on a device, then try again."
        case .notFound:
            "Spotify couldn't find that."
        case .http(let status, let message):
            "Spotify answered with an error (\(status)\(message.isEmpty ? "" : ": \(message)")). Try again later."
        }
    }

    /// "at 14:05", or with the day if that is not today.
    static func time(_ date: Date, now: Date) -> String {
        Calendar.current.isDate(date, inSameDayAs: now)
            ? "at \(date.formatted(date: .omitted, time: .shortened))"
            : "on \(date.formatted(.dateTime.month().day().hour().minute()))"
    }
}

/// What to show for `error`.
public func spotifyMessage(for error: any Error, now: Date = Date()) -> String {
    switch error {
    case let error as SpotifyError: error.message(now: now)
    case let error as URLError where error.code == .notConnectedToInternet || error.code == .networkConnectionLost:
        "No internet connection."
    case is URLError: "Couldn't reach Spotify. Try again."
    case is DecodingError: "Spotify sent an answer Underlay doesn't understand."
    default: error.localizedDescription
    }
}

/// The `{"error": …}` body of the Web API.
struct SpotifyFailure: Decodable {
    struct Detail: Decodable {
        let message: String?
        let reason: String?
    }
    let error: Detail

    static func error(status: Int, body: Data, isPlayerCommand: Bool) -> SpotifyError {
        let detail = (try? JSONDecoder().decode(SpotifyFailure.self, from: body))?.error
        // Spotify's docs say to rely on the reason; the text is only a second hint, as not every refusal has one.
        let text = (detail?.message ?? "").lowercased()
        switch status {
        case 403 where detail?.reason == "PREMIUM_REQUIRED" || text.contains("premium"): return .premiumNeeded
        case 403 where text.contains("scope"): return .missingPermission
        case 403: return isPlayerCommand ? .refusedByPlayer : .notAllowed
        case 404: return isPlayerCommand ? .noDevice : .notFound
        default: return .http(status: status, message: detail?.message ?? HTTPURLResponse.localizedString(forStatusCode: status))
        }
    }
}
