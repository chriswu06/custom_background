import AppKit
import SwiftUI
import UnderlayCore

/// One panel of Front. The host makes it when it is first shown and keeps it until it is turned off
/// or Underlay quits, so work in it goes on while something else is on screen.
@MainActor
protocol PanelContent: AnyObject {
    /// False hides the panel everywhere, for one that is not finished.
    static var isBuilt: Bool { get }

    init(context: PanelContext)

    /// Fills the window. Always the same view. It starts with a `PanelHeader`.
    var view: NSView { get }

    /// Puts the keyboard into the panel's main text field. Return does this while nothing is typed in, and so does the
    /// first letter, which then goes into the field. A field in SwiftUI may take it a moment later.
    func focus()

    /// True for panels made for writing: they take the keyboard as soon as their tab is clicked.
    var isForWriting: Bool { get }

    /// False while typing should do nothing by itself, as in a terminal whose shell has ended.
    var takesLetters: Bool { get }

    /// A key pressed while nothing is typed in. Return true if the panel used it. The keys that
    /// switch panels never arrive here; unused, Return calls `focus()` and Esc leaves Front.
    func handleKey(_ event: NSEvent) -> Bool

    /// True while plain arrow keys mean something in the panel itself, such as the next photo. Then they
    /// go to `handleKey`, and only the other pair of shortcuts switches panels.
    var usesArrowKeys: Bool { get }

    func didShow()
    func didHide()

    /// Shows one thing in the panel, such as a tab, after a click on a notice about it. The panel is on screen.
    /// `item` is what the panel gave the notice; it may be gone by now.
    func reveal(_ item: String)

    /// Whether the panel would have this thing in view when it is on screen, so that no notice about it is needed.
    func isShowing(_ item: String) -> Bool

    /// What would be lost by ending the panel, as a sentence such as "2 terminal tabs are still
    /// running.", or nil. The user is asked before quitting or turning the panel off.
    var runningWork: String? { get }

    /// Ends every process and server the panel started.
    func shutDown()

    /// Called when Underlay starts, quits, and after every change in Settings, for what goes on without the panel
    /// being open. `isOn` is whether the user has the panel turned on.
    static func follow(isOn: Bool, context: PanelContext)

    /// The panel's own controls in Settings → Panels, as rows of a grouped form.
    static func settingsView(context: PanelContext) -> AnyView?
}

extension PanelContent {
    func focus() {}
    var isForWriting: Bool { false }
    var takesLetters: Bool { true }
    func handleKey(_ event: NSEvent) -> Bool { false }
    var usesArrowKeys: Bool { false }
    func didShow() {}
    func didHide() {}
    func reveal(_ item: String) {}
    func isShowing(_ item: String) -> Bool { false }
    var runningWork: String? { nil }
    func shutDown() {}
    static func follow(isOn: Bool, context: PanelContext) {}
    static func settingsView(context: PanelContext) -> AnyView? { nil }
}

/// What a panel can use from the rest of the app.
@MainActor
struct PanelContext {
    let overlay: OverlayState
    /// True with `--demo`: show made-up content, and leave the user's files, apps and accounts alone.
    let isDemo: Bool
    /// Leaves Front, so that an app the panel just opened is in view.
    let showTranslucent: () -> Void
    /// Stays in Front, but lets an app that just opened be over it, until Underlay is clicked or `show` is called.
    let stepBack: () -> Void
    /// Goes to Front on this panel.
    let show: (PanelID) -> Void
    /// Opens this panel's own settings.
    let openSettings: (PanelID) -> Void
    /// Goes to the calendar, on the week of this day.
    let showCalendar: (Date) -> Void
    /// Opens a folder in the VS Code panel, or with nil only goes there.
    let showCode: (String?) -> Void
    /// Opens a web page in the Browser panel, or in the user's browser if the panel is turned off.
    let showPage: (URL) -> Void
    /// Opens a route: in the Maps panel if it is one of Waze's and the panel is on, otherwise in the user's browser or Apple Maps.
    let showMap: (URL) -> Void
    /// Announces something, unless the user is looking at it.
    let notify: (Notice) -> Void
    /// Holds alerts and badges back, or shows them again and returns how many alerts there were.
    let setQuiet: (Bool) -> Int
}

/// Every panel but the calendar.
enum PanelRegistry {
    @MainActor static let types: [PanelID: any PanelContent.Type] = [
        .journal: JournalPanel.self,
        .apps: AppsPanel.self,
        .notes: NotesPanel.self,
        .calculator: CalculatorPanel.self,
        .terminal: TerminalPanel.self,
        .messages: MessagesPanel.self,
        .calls: CallsPanel.self,
        .gmail: GmailPanel.self,
        .slack: SlackPanel.self,
        .drive: DrivePanel.self,
        .maps: MapsPanel.self,
        .browser: BrowserPanel.self,
        .github: GitHubPanel.self,
        .files: FilesPanel.self,
        .weather: WeatherPanel.self,
        .news: NewsPanel.self,
        .focus: FocusPanel.self,
        .habits: HabitsPanel.self,
        .screenTime: ScreenTimePanel.self,
        .photos: PhotosPanel.self,
        .clipboard: ClipboardPanel.self,
        .vscode: VSCodePanel.self,
        .claude: ClaudePanel.self,
        .spotify: SpotifyPanel.self,
        .clock: ClockPanel.self,
        .controls: ControlsPanel.self,
        .mold: MoldPanel.self,
    ]

    @MainActor static var built: Set<PanelID> {
        Set(types.filter { $0.value.isBuilt }.keys).union([.calendar])
    }
}
