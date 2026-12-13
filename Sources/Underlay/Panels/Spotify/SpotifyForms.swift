import SwiftUI
import UnderlayCore

/// What is missing before the library, search and other devices can be shown.
struct SpotifySetupView: View {
    let model: SpotifyModel

    var body: some View {
        let session = model.session
        switch session.phase {
        case .starting, .signedIn: ProgressView().controlSize(.small)
        case .noClient:
            SpotifyMessage("This needs your Spotify account",
                           detail: "Spotify wants every app to be entered on its developer site first. Settings has the steps; it takes a few minutes, once.",
                           button: "Show the Steps") { model.setUp() }
        case .signedOut:
            SpotifyMessage("This needs your Spotify account", detail: session.message ?? "Your browser opens Spotify's sign-in page.",
                           button: "Sign In…") { model.setUp() }
        case .waitingForBrowser:
            SpotifyMessage("Continue in your browser", detail: "Allow Underlay there, then come back.", button: "Cancel") { session.cancelSignIn() }
        }
    }
}

/// The name and description of a playlist.
struct PlaylistForm: View {
    @Bindable var model: SpotifyModel
    let isNew: Bool
    let adding: SpotifyItem?
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Name", text: $model.draft.name).focused($isNameFocused)
            TextField("Description (optional)", text: $model.draft.about)
            HStack {
                Toggle("Show on my profile", isOn: $model.draft.isPublic).toggleStyle(.checkbox)
                Spacer()
                if model.isSaving { ProgressView().controlSize(.small) }
                Button("Cancel") { model.back() }.buttonStyle(.bordered)
                Button(isNew ? "Create" : "Save") { model.saveDraft() }.buttonStyle(.borderedProminent).disabled(model.isSaving)
            }
            if let adding { Text("“\(adding.name)” is added to it.").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
        .textFieldStyle(.roundedBorder)
        .onSubmit { model.saveDraft() }
        .padding(14)
        .frame(maxWidth: 480, maxHeight: .infinity)
        .slidesIn()
        .task { isNameFocused = true } // in onAppear it is too early, the field isn't in the window yet
    }
}
