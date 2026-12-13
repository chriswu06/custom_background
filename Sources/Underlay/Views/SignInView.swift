import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UnderlayCore

/// The steps from first launch to a signed-in calendar, in a window of their own: the background
/// can't be clicked, and Front would cover the browser.
struct SignInView: View {
    static let size = CGSize(width: 420, height: 300)

    let account: AccountSession

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "calendar").font(.system(size: 40)).foregroundStyle(.secondary)
            switch account.phase {
            case .starting, .signedIn:
                EmptyView()
            case .needsClient:
                Text("Choose your Google OAuth client file").font(.title3.weight(.semibold))
                Text("Create a Desktop app client in Google Cloud Console, then download its JSON.")
                    .foregroundStyle(.secondary)
                Button("Choose client_secret JSON…", action: chooseClient).buttonStyle(.borderedProminent)
            case .signedOut:
                Text("Connect your Google Calendar").font(.title3.weight(.semibold))
                Button(account.message == nil ? "Sign in with Google" : "Try Again") {
                    Task { await account.signIn() }
                }
                .buttonStyle(.borderedProminent)
                Button("Use a different client file…", action: chooseClient).buttonStyle(.link)
            case .waitingForBrowser:
                ProgressView().controlSize(.small)
                Text("Waiting for browser…")
                // Google's blocked page never returns to the app, so the wait would look stuck.
                Text("If Google says “Access blocked”, cancel here. In Google Cloud Console, open Google Auth Platform → Audience and add your account under Test users, then try again.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Cancel") { account.cancelSignIn() }
            }
            if let message = account.message {
                Text(message).foregroundStyle(.red).textSelection(.enabled)
            }
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private func chooseClient() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Choose the client_secret JSON you downloaded from Google Cloud Console."
        panel.level = .modalPanel // above the overlay in Front
        NSApp.activate()
        guard panel.runModal() == .OK, let file = panel.url else { return }
        Task { await account.chooseClient(file) }
    }
}

/// The overlay's content outside demo mode: the week once signed in.
struct AccountView: View {
    let account: AccountSession
    let overlay: OverlayState
    let actions: (CalendarStore) -> WeekActions

    var body: some View {
        if let store = account.store {
            WeekView(store: store, actions: actions(store), isInteractive: overlay.isInteractive)
                .id(ObjectIdentifier(store))
        } else if account.phase != .starting {
            VStack(spacing: 6) {
                Text("Not signed in").font(.title3.weight(.semibold))
                Text("Choose Sign In… from the calendar icon in the menu bar.").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The overlay's content in demo mode.
struct DemoView: View {
    let store: CalendarStore
    let overlay: OverlayState
    let actions: WeekActions

    var body: some View { WeekView(store: store, actions: actions, isInteractive: overlay.isInteractive) }
}
