import Foundation

/// What Underlay expects of Clay's Rive file. docs/clay-animation-guide.md explains each name to the animator; change both together.
/// Underlay drives the file through Data Binding: it sets the properties of the artboard's view model and fires its triggers.
/// A file may leave any property out: Underlay only sets the ones the view model has.
public enum ClayRive {
    public static let fileName = "clay.riv"
    public static let artboard = "Clay"
    public static let stateMachine = "Clay"
    /// The artboard's view model, which the state machine is bound to.
    public static let viewModel = "Clay"

    /// Properties of the view model `Clay`. The idles are triggers too, named after `ClayIdle`.
    public enum Property {
        /// Enum with the values spring, summer, fall and winter (or a number: see `number(for:)`): the outfit.
        public static let season = "season"
        /// Boolean: the translucent, glass Clay.
        public static let glass = "glass"
        /// Boolean: on while the Mac has been left alone for a while; Clay dozes off, and wakes when it turns off.
        public static let dozing = "dozing"
        /// Boolean: the pointer is over Clay.
        public static let hover = "hover"
        /// Trigger: one blink. Underlay fires it at uneven intervals, now and then twice in a row.
        public static let blink = "blink"
        /// Every trigger Underlay may fire.
        public static let triggers = [blink] + ClayIdle.allCases.map(\.rawValue)
    }

    /// The outfit as an enum value of `season`.
    public static func name(for season: Season) -> String { season.rawValue }

    /// The outfit as a number, for a `season` that is a number. Fixed numbers, not an order that could change.
    public static func number(for season: Season) -> Double {
        switch season {
        case .spring: 0
        case .summer: 1
        case .fall: 2
        case .winter: 3
        }
    }

    /// The folder where a `clay.riv` that the user drops in is found, before the one inside the app, while Settings → Appearance →
    /// "Play animations from Clay's folder" is on, which it is by default (the user's choice, 2026-12-15). Any program of the user's can
    /// write there, and Rive's parser (which can also run scripts in a file) reads it inside Underlay, with Underlay's permissions; so
    /// links and large files are refused, and turning the setting off stops the folder from being read at all.
    public static let dropFolder = URL.homeDirectory.appending(path: "Library/Application Support/Underlay/Clay", directoryHint: .isDirectory)

    /// The file to play: the user's, if the folder is in use, then the app's own. Nil: Clay is shown as a still picture.
    public static func file(in dropFolder: URL?, bundled: URL?, exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }) -> URL? {
        if let dropped = dropFolder?.appending(path: fileName, directoryHint: .notDirectory), exists(dropped) { return dropped }
        return bundled.flatMap { exists($0) ? $0 : nil }
    }

    /// Bigger files are not read. Clay with every outfit is about 3 MB.
    public static let largestFile = 20 * 1024 * 1024

    /// Why a dropped file isn't read, or nil if it may be: not a link to somewhere else, and not too big.
    public static func refusal(isLink: Bool, size: Int) -> String? {
        if isLink { return "it is a link to another file; put the file itself in Clay's folder." }
        if size > largestFile { return "it is larger than \(largestFile / 1024 / 1024) MB." }
        return nil
    }
}

/// Whether Clay is shown, from Settings → Appearance. How he looks is not a choice: glass in Translucent, where everything on the
/// desktop is glass, and solid in Front. Earlier builds offered "solid" and "glass" too; those read as `shown`.
public enum ClayStyle: String, CaseIterable, Identifiable, Sendable {
    case shown = "mixed"
    case off

    public var id: Self { self }

    /// Nil: no Clay. `inFront` is whether the window is in Front rather than Translucent.
    public func isGlass(inFront: Bool) -> Bool? {
        switch self {
        case .shown: !inFront
        case .off: nil
        }
    }
}
