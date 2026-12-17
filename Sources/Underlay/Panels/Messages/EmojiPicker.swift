import SwiftUI
import UnderlayCore

/// Every emoji to react with, by group or by name, with the skin tone chosen last and the ones used lately first.
struct EmojiPicker: View {
    /// The user's reaction to the text, which choosing again takes back.
    let chosen: String?
    let choose: (String) -> Void

    @AppStorage("messagesEmojiTone") private var tone = 0
    @AppStorage(RecentEmoji.key) private var recentList = ""
    @State private var search = ""
    @FocusState private var isSearching: Bool

    private static let columns = 9, cell: CGFloat = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField("Search Emoji", text: $search).textFieldStyle(.roundedBorder).focused($isSearching)
                toneMenu
            }
            ScrollViewReader { scroll in
                if search.isEmpty {
                    HStack(spacing: 0) {
                        ForEach(EmojiCatalog.groups) { group in
                            Button { withAnimation { scroll.scrollTo(group.id, anchor: .top) } } label: {
                                Image(systemName: Self.symbol(group.id)).frame(maxWidth: .infinity, minHeight: 22).contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .help(group.id)
                            .accessibilityLabel(group.id)
                        }
                    }
                }
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.cell), spacing: 2), count: Self.columns), alignment: .leading, spacing: 2,
                              pinnedViews: .sectionHeaders) {
                        if search.isEmpty {
                            let recent = RecentEmoji.list(recentList)
                            if !recent.isEmpty {
                                Section { ForEach(recent, id: \.self) { cell($0, name: EmojiCatalog.find($0)?.name ?? $0) } } header: { header("Used Lately") }
                            }
                            ForEach(EmojiCatalog.groups) { group in
                                Section { ForEach(group.emoji, id: \.text) { cell($0.toned(tone), name: $0.name) } } header: { header(group.id).id(group.id) }
                            }
                        } else {
                            ForEach(EmojiCatalog.search(search), id: \.text) { cell($0.toned(tone), name: $0.name) }
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .frame(height: 250)
                .overlay {
                    if !search.isEmpty, EmojiCatalog.search(search).isEmpty { Text("No emoji is called that").font(.callout).foregroundStyle(.secondary) }
                }
            }
        }
        .frame(width: CGFloat(Self.columns) * (Self.cell + 2) + 4)
        .task { isSearching = true }
    }

    private func cell(_ emoji: String, name: String) -> some View {
        let isChosen = chosen.map { EmojiCatalog.same($0, emoji) } ?? false
        return Button { choose(emoji) } label: {
            Text(emoji).font(.system(size: 20)).frame(width: Self.cell, height: Self.cell)
                .background(isChosen ? Color.accentColor.opacity(0.35) : .clear, in: .circle)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(isChosen ? "\(name): take it back" : name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.meta).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3).background(.regularMaterial)
    }

    private var toneMenu: some View {
        Menu {
            Picker("Skin Tone", selection: $tone) {
                ForEach(0...5, id: \.self) { tone in Text("\(Self.hand(tone))  \(Self.toneNames[tone])").tag(tone) }
            }
            .pickerStyle(.inline)
        } label: {
            Text(Self.hand(tone))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Skin tone")
        .accessibilityLabel("Skin tone: \(Self.toneNames[tone])")
    }

    private static let toneNames = ["Default", "Light", "Medium Light", "Medium", "Medium Dark", "Dark"]
    private static func hand(_ tone: Int) -> String { ["👋", "👋🏻", "👋🏼", "👋🏽", "👋🏾", "👋🏿"][min(max(tone, 0), 5)] }

    private static func symbol(_ group: String) -> String {
        switch group {
        case "Smileys & Emotion": "face.smiling"
        case "People & Body": "hand.wave"
        case "Animals & Nature": "pawprint"
        case "Food & Drink": "fork.knife"
        case "Travel & Places": "car"
        case "Activities": "soccerball"
        case "Objects": "lightbulb"
        case "Symbols": "heart"
        case "Flags": "flag"
        default: "circle"
        }
    }
}

/// The emoji reacted with lately from Underlay, newest first, kept as one line in the settings.
enum RecentEmoji {
    static let key = "messagesRecentEmoji"
    static let most = 18

    static func list(_ stored: String) -> [String] { stored.split(separator: " ").map(String.init) }

    static func add(_ emoji: String) {
        let defaults = UserDefaults.standard
        let now = [emoji] + list(defaults.string(forKey: key) ?? "").filter { !EmojiCatalog.same($0, emoji) }
        defaults.set(now.prefix(most).joined(separator: " "), forKey: key)
    }
}
