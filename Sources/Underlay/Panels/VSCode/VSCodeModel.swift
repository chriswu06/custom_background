import AppKit
import UnderlayCore
import WebKit

/// The server and the page it serves. The panel and its settings share one.
@MainActor @Observable
final class VSCodeModel {
    static let shared = VSCodeModel(
        settings: VSCodeSettings(),
        directory: .applicationSupportDirectory.appending(path: "Underlay/VSCode", directoryHint: .isDirectory),
        dataStore: { WKWebsiteDataStore(forIdentifier: UUID(uuidString: "6E0B4C1E-52A7-4B0D-9C56-7D1D3F0A8E21")!) })
    /// Shows a made-up page. Starts, reads and stores nothing.
    static let demo = VSCodeModel(settings: nil, directory: .temporaryDirectory, dataStore: { .nonPersistent() })

    let server: VSCodeServer
    let isDemo: Bool
    /// Something the user should know while the editor stays open.
    var notice: String?
    private(set) var chosenFolder: String?
    private(set) var isForgetting = false

    @ObservationIgnored var showTranslucent: () -> Void = {}
    /// The editor, or the demo's page, while it is on screen.
    @ObservationIgnored weak var webView: WKWebView?
    @ObservationIgnored private var page: VSCodePage?
    /// What the page has open.
    @ObservationIgnored private var opened: String?
    /// Asked for before there was a page.
    @ObservationIgnored private var requested: String?
    @ObservationIgnored private let settings: VSCodeSettings
    @ObservationIgnored private let makeDataStore: () -> WKWebsiteDataStore

    /// Without `settings` it is the demo.
    private init(settings: VSCodeSettings?, directory: URL, dataStore: @escaping () -> WKWebsiteDataStore) {
        isDemo = settings == nil
        self.settings = settings ?? VSCodeSettings(defaults: UserDefaults())
        makeDataStore = dataStore
        server = VSCodeServer(settings: self.settings, directory: directory, findCommand: { VSCodeApp.command })
        chosenFolder = isDemo ? nil : self.settings.chosenFolder
    }

    // MARK: The server

    func start() {
        guard !isDemo, !isForgetting else { return }
        notice = nil
        server.start()
    }

    func shutDown() {
        closePage()
        server.stop()
    }

    /// VS Code keeps unsaved files by itself and brings them back, so they are no reason to ask, except
    /// on a temporary port, where it won't find them again. A command in a terminal just ends.
    var runningWork: String? {
        guard case .running(let address) = server.phase else { return nil }
        var work: [String] = []
        if server.hasRunningCommand { work.append("A command is still running in VS Code’s terminal.") }
        if address.isTemporary { work.append("Files you have not saved in VS Code will be lost, because it runs on a temporary port.") }
        return work.isEmpty ? nil : work.joined(separator: " ")
    }

    // MARK: The page

    /// Opens the editor at `address` with the folder to start with.
    func openPage(at address: VSCodeAddress) -> WKWebView {
        closePage()
        let page = VSCodePage(address: address, dataStore: makeDataStore())
        page.onLeave = { [weak self] in self?.openOutside($0) }
        page.onNotice = { [weak self] in self?.notice = $0 }
        page.onFailure = { [weak self] in self?.server.fail($0) }
        page.onOpen = { [weak self] opened in
            let path: String? = if case .item(let path) = opened { path } else { nil }
            self?.opened = path
            self?.settings.lastFolder = path
        }
        self.page = page
        webView = page.webView
        page.open(requested ?? folderAtStart())
        requested = nil
        if address.isTemporary {
            notice = "Another program uses VS Code’s usual port, so the settings, sign-ins and unsaved files you have here are missing. Quit that program, then quit Underlay and open it again."
        }
        return page.webView
    }

    private func folderAtStart() -> String? {
        guard let folder = settings.folderAtStart else { return nil }
        if FileManager.default.fileExists(atPath: folder) { return folder }
        notice = "“\(URL(filePath: folder).lastPathComponent)” was not found, so VS Code started without a folder."
        return nil
    }

    func closePage() {
        page?.close()
        page = nil
        opened = nil
        webView = nil
    }

    func reload() { page?.reload() }

    /// Opens a folder or workspace here, or as soon as the editor has started.
    func open(_ path: String) {
        guard !isDemo else { return }
        guard let page else {
            requested = path
            return start()
        }
        // Loading it again would close what is open in it.
        if opened != path { page.open(path) }
    }

    func openFolder() {
        guard let page, let window = page.webView.window else { return }
        VSCodeFilePanels.chooseFolder(for: window, button: "Open") { path in
            guard let path else { return }
            page.open(path)
        }
    }

    /// Front would cover the browser.
    func openOutside(_ url: URL) {
        guard !isDemo else { return }
        showTranslucent()
        NSWorkspace.shared.open(url)
    }

    // MARK: Settings

    func chooseFolderAtStart(for window: NSWindow?) {
        VSCodeFilePanels.chooseFolder(for: window, button: "Choose") { [weak self] path in
            guard let path else { return }
            self?.useFolderAtStart(path)
        }
    }

    /// Nil for the one that was open last.
    func useFolderAtStart(_ path: String?) {
        settings.chosenFolder = path
        chosenFolder = path
    }

    func forget() {
        guard !isDemo, !isForgetting else { return }
        isForgetting = true
        notice = nil
        closePage()
        do { try server.forget() } catch { notice = "Some files could not be deleted: \(error.localizedDescription)" }
        chosenFolder = nil
        Task {
            await makeDataStore().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
            isForgetting = false
        }
    }
}
