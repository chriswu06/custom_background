import SwiftUI
import UnderlayCore

/// Where the entries are.
struct JournalSettings: View {
    let context: PanelContext

    var body: some View {
        let path = SharedJournal.folder(isDemo: context.isDemo).path
        Section {
            HStack {
                Text((path as NSString).abbreviatingWithTildeInPath)
                    .lineLimit(2).truncationMode(.middle).textSelection(.enabled).help(path)
                Spacer(minLength: 8)
                Button("Show in Finder") {
                    SharedJournal.showInFinder(SharedJournal.folder(isDemo: context.isDemo).placeInFinder(), context: context)
                }
            }
        } header: {
            Text("Entries")
        } footer: {
            SettingsNote("They stay on this Mac, one text file for each day. Underlay sends them nowhere.")
        }
    }
}
