import AppKit
import SwiftUI
import UnderlayCore

/// The panel's rows in Settings: the account with the steps to connect it, and the lyrics.
struct SpotifySettingsView: View {
    @Bindable var session: SpotifySession

    var body: some View {
        Section("Account") {
            accountRow
            if let message = session.message { Text(message).font(.callout).foregroundStyle(.orange) }
            Text("Without an account the panel shows and controls what the Spotify app on this Mac plays. The library, search, queue and other devices need one.")
                .font(.callout).foregroundStyle(.secondary)
        }
        if session.phase != .signedIn {
            Section("Connect your account") {
                step(1) {
                    Text("On Spotify's developer site, sign in and choose Create app. Any name and description will do. The site asks you to agree to its terms.")
                    Link("Open developer.spotify.com/dashboard", destination: URL(string: "https://developer.spotify.com/dashboard")!)
                }
                step(2) {
                    Text("As Redirect URI, add exactly this address:")
                    HStack {
                        Text(SpotifyAuth.registeredRedirect).font(.callout.monospaced()).textSelection(.enabled)
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(SpotifyAuth.registeredRedirect, forType: .string)
                        }
                        .controlSize(.small)
                    }
                }
                step(3) { Text("Under “Which API/SDKs are you planning to use?” tick Web API, and save.") }
                step(4) {
                    Text("Copy the Client ID from the app's settings to here. The client secret isn't needed.")
                    TextField("Client ID", text: $session.clientID, prompt: Text("32 letters and digits")).font(.callout.monospaced())
                    if !session.clientID.isEmpty, !SpotifySession.isClientID(session.clientID) {
                        Text("A Client ID has 32 digits and letters from a to f.").font(.caption).foregroundStyle(.orange)
                    }
                }
                Text("The owner of the app needs Spotify Premium. Besides you, up to five people can use it; add each of them under User Management on the same site.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        Section("Lyrics") {
            Toggle("Show lyrics", isOn: $session.showsLyrics)
            Text("They come from lrclib.net, which gets the song's title, artist, album and length while the Lyrics screen is open. Nothing about you is sent.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .task { await session.start() }
    }

    @ViewBuilder private var accountRow: some View {
        switch session.phase {
        case .starting: Text("Connecting…").foregroundStyle(.secondary)
        case .noClient: LabeledContent("Not connected") { Button("Sign In…") {}.disabled(true).help("Enter a Client ID first") }
        case .signedOut: LabeledContent("Not signed in") { Button("Sign In…") { Task { await session.signIn() } } }
        case .waitingForBrowser: LabeledContent("Continue in your browser…") { Button("Cancel") { session.cancelSignIn() } }
        case .signedIn: LabeledContent(session.profile?.name ?? "Signed in") { Button("Sign Out") { Task { await session.signOut() } } }
        }
    }

    private func step(_ number: Int, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number).").foregroundStyle(.secondary).monospacedDigit()
            VStack(alignment: .leading, spacing: 5) { content() }
        }
    }
}
