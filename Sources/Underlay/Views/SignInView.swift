import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UnderlayCore

/// What the overlay shows until there is a signed-in calendar.
struct SignInView: View {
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
                Button("Cancel") { account.cancelSignIn() }
            }
            if let message = account.message {
                Text(message).foregroundStyle(.red).textSelection(.enabled)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 380)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

/// The overlay's content outside demo mode: the week once signed in, the sign-in steps until then.
struct AccountView: View {
    let account: AccountSession
    let actions: (CalendarStore) -> WeekActions

    var body: some View {
        if let store = account.store {
            WeekView(store: store, actions: actions(store)).id(ObjectIdentifier(store))
        } else {
            SignInView(account: account)
        }
    }
}
