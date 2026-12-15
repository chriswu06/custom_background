import SwiftUI
import UnderlayCore

/// Beside the player in a wide window: what was played last at the left, what comes next at the right. Quiet glass that only fills
/// room the player doesn't need, and is left out when there is nothing to show.
struct SpotifySide: View {
    enum Kind { case recent, upNext }

    static let width: CGFloat = 250

    let kind: Kind
    let model: SpotifyModel
    let artwork: ArtworkStore

    private var items: [SpotifyItem] { kind == .recent ? model.recent : model.upNext }
    private var title: String { kind == .recent ? "Recently Played" : "Up Next" }

    /// Whether there is anything to put in it.
    static func hasContent(_ kind: Kind, in model: SpotifyModel) -> Bool {
        kind == .recent ? !model.recent.isEmpty || model.recentNeedsSignIn : !model.upNext.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(.headline, design: .rounded).weight(.bold)).padding(.horizontal, 8).padding(.bottom, 4)
            if kind == .recent, model.recentNeedsSignIn {
                Text("To see what you played, sign in to Spotify again: Underlay now asks for that too.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8)
                Button("Spotify Settings…", action: model.openSettings).padding(.horizontal, 8).padding(.top, 4)
            } else {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    SideRow(item: item, artwork: artwork, play: kind == .recent ? { model.playAgain(item) } : nil)
                }
            }
        }
        .padding(10)
        .frame(width: Self.width, alignment: .leading)
        .glassCard(18)
        .transition(.opacity)
    }
}

private struct SideRow: View {
    let item: SpotifyItem
    let artwork: ArtworkStore
    /// Nil for a row that only says what comes.
    let play: (() -> Void)?
    @State private var isHovered = false

    var body: some View {
        let row = HStack(spacing: 10) {
            SpotifyArtwork(item: item, store: artwork, side: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).font(.callout.weight(.semibold)).lineLimit(1)
                Text(item.artists.first ?? item.collection ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if play != nil, isHovered { Image(systemName: "play.fill").font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.primary.opacity(isHovered && play != nil ? 0.08 : 0)))
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        if let play {
            Button(action: play) { row }.buttonStyle(.plain).help("Play \(item.name)").accessibilityHint("Plays it")
        } else {
            row
        }
    }
}
