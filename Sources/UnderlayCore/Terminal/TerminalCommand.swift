import Darwin
import Foundation

/// What to run in a terminal.
public struct TerminalCommand: Equatable, Sendable {
    public var executable: URL
    public var arguments: [String]
    /// What the program is told it was started as, if not its path.
    public var argumentZero: String?
    public var environment: [String: String]
    public var folder: URL

    public init(executable: URL, arguments: [String] = [], argumentZero: String? = nil,
                environment: [String: String] = TerminalEnvironment.make(), folder: URL) {
        self.executable = executable
        self.arguments = arguments
        self.argumentZero = argumentZero
        self.environment = environment
        self.folder = folder
    }

    /// The user's own shell, in their home folder. It reads their profile, which also completes `PATH`.
    public static func loginShell(account: UserAccount = .current,
                                  base: [String: String] = ProcessInfo.processInfo.environment) -> TerminalCommand {
        let shell = URL(filePath: account.shell, directoryHint: .notDirectory)
        return TerminalCommand(executable: shell,
                               // The dash is how a shell learns that it is a login shell.
                               argumentZero: "-" + shell.lastPathComponent,
                               environment: TerminalEnvironment.make(base: base, account: account),
                               folder: URL(filePath: account.home, directoryHint: .isDirectory))
    }

    /// A shell that knows nothing about the user: no profile, no history, and `home` as its home folder.
    public static func demoShell(home: URL) -> TerminalCommand {
        let account = UserAccount(name: "demo", home: home.path, shell: "/bin/zsh")
        var environment = TerminalEnvironment.make(base: [:], account: account)
        environment["PROMPT"] = "%F{blue}%~%f %# "
        return TerminalCommand(executable: URL(filePath: account.shell), arguments: ["-f"], environment: environment, folder: home)
    }
}

public enum TerminalEnvironment {
    /// The variables for a program in a terminal. Of `base` only what describes the user's login session
    /// is kept: the rest concerns Underlay, or whatever it was started from.
    public static func make(base: [String: String] = ProcessInfo.processInfo.environment, account: UserAccount = .current,
                            locale: Locale = .current,
                            isLocaleKnown: (String) -> Bool = isLocaleInstalled) -> [String: String] {
        var result = base.filter { kept.contains($0.key) || $0.key.hasPrefix("LC_") }
        result["HOME"] = account.home
        result["USER"] = account.name
        result["LOGNAME"] = account.name
        result["SHELL"] = account.shell
        // The system's own. A login shell adds the rest.
        result["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        result["TERM"] = "xterm-256color"
        result["COLORTERM"] = "truecolor"
        result["TERM_PROGRAM"] = "Underlay"
        if result["LANG"] == nil, result["LC_ALL"] == nil {
            let parts = [locale.language.languageCode?.identifier, locale.region?.identifier].compactMap(\.self)
            let name = parts.joined(separator: "_") + ".UTF-8"
            result["LANG"] = isLocaleKnown(name) ? name : "en_US.UTF-8"
        }
        return result
    }

    private static let kept: Set<String> = ["LANG", "TMPDIR", "SSH_AUTH_SOCK", "__CF_USER_TEXT_ENCODING"]

    /// Whether command line programs can use this locale.
    public static func isLocaleInstalled(_ name: String) -> Bool {
        let everything = LC_COLLATE_MASK | LC_CTYPE_MASK | LC_MESSAGES_MASK | LC_MONETARY_MASK | LC_NUMERIC_MASK | LC_TIME_MASK
        guard let locale = newlocale(everything, name, nil) else { return false }
        freelocale(locale)
        return true
    }
}
