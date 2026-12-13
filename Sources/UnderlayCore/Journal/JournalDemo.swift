import Foundation

/// A made-up week of entries, as ordinary files in a folder of their own.
public enum JournalDemo {
    public static func make(in folder: String, today: JournalDay) throws {
        let folder = JournalFolder(path: folder)
        try folder.make()
        for (daysAgo, text) in entries {
            try JournalFolder.write(folder.file(today.adding(days: -daysAgo)), Data(text.utf8))
        }
    }

    private static let entries: [(daysAgo: Int, text: String)] = [
        (0, """
        # A slow start

        Rain since six. Made the *good* coffee and watched the ferry come in late.

        ## Before lunch
        - sand the second shelf
        - ask Sam about the **blue** paint
        - call the lighthouse museum

        The shelf is nearly straight now, which is more than can be said for the wall.

        """),
        (1, """
        # Harbor walk

        Out to the end of the pier and back. Counted eleven herons, or the same heron *eleven times*.

        1. New boots: **still too stiff**
        2. Old scarf: perfect

        """),
        (2, "Too tired to write much. Good tired, though.\n"),
        (4, """
        ## The paper lanterns

        They glow best right after sunset. Hung three above the balcony, and the neighbors' cat approves.

        """),
        (6, "Found the missing puzzle piece. It was in the tea tin. Nobody will say why.\n"),
        (11, "# First snow\n\nIt lasted nine minutes.\n"),
        (34, "Planted garlic. See you in **July**.\n"),
    ]
}
