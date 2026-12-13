import Foundation
import Testing
@testable import UnderlayCore

@Suite struct TerminalCommandTests {
    let account = UserAccount(name: "someone", home: "/Users/someone", shell: "/bin/zsh")

    func environment(_ base: [String: String], locale: String = "en_GB") -> [String: String] {
        TerminalEnvironment.make(base: base, account: account, locale: Locale(identifier: locale),
                                 isLocaleKnown: { ["en_GB.UTF-8", "en_US.UTF-8", "zh_TW.UTF-8"].contains($0) })
    }

    @Test func programsLearnWhichTerminalThisIs() {
        let result = environment([:])
        #expect(result["TERM"] == "xterm-256color")
        #expect(result["COLORTERM"] == "truecolor")
        #expect(result["TERM_PROGRAM"] == "Underlay")
    }

    @Test func theAccountComesFromTheUserDatabase() {
        let result = environment(["HOME": "/tmp/other", "SHELL": "/bin/sh", "USER": "root"])
        #expect(result["HOME"] == "/Users/someone")
        #expect(result["SHELL"] == "/bin/zsh")
        #expect(result["USER"] == "someone")
        #expect(result["LOGNAME"] == "someone")
    }

    @Test func variablesOfTheLaunchingProgramStayOut() {
        let result = environment(["CLAUDECODE": "1", "UNDERLAY_CMD": "/x", "XPC_SERVICE_NAME": "y", "SHLVL": "4",
                                  "PATH": "/some/virtualenv/bin:/usr/bin", "PWD": "/x", "TERM_PROGRAM_VERSION": "3"])
        #expect(Set(result.keys) == ["TERM", "COLORTERM", "TERM_PROGRAM", "HOME", "SHELL", "USER", "LOGNAME", "PATH", "LANG"])
        #expect(result["PATH"] == "/usr/bin:/bin:/usr/sbin:/sbin")
    }

    @Test func whatBelongsToTheLoginSessionStays() {
        let base = ["TMPDIR": "/var/t/", "SSH_AUTH_SOCK": "/s", "LC_TIME": "de_DE.UTF-8", "__CF_USER_TEXT_ENCODING": "0x1F5:0:0"]
        let result = environment(base)
        for (key, value) in base { #expect(result[key] == value) }
    }

    @Test func aLanguageIsSetOnlyIfNoneIs() {
        #expect(environment([:])["LANG"] == "en_GB.UTF-8")
        #expect(environment([:], locale: "zh-Hant_TW")["LANG"] == "zh_TW.UTF-8")
        // English spoken in a country without such a locale.
        #expect(environment([:], locale: "en_DE")["LANG"] == "en_US.UTF-8")
        #expect(environment(["LANG": "fr_FR.UTF-8"])["LANG"] == "fr_FR.UTF-8")
        #expect(environment(["LC_ALL": "fr_FR.UTF-8"])["LANG"] == nil)
    }

    @Test func theShellStartsAsALoginShellAtHome() {
        let command = TerminalCommand.loginShell(account: account, base: [:])
        #expect(command.executable.path == "/bin/zsh")
        #expect(command.argumentZero == "-zsh")
        #expect(command.arguments.isEmpty)
        #expect(command.folder.path == "/Users/someone")
    }

    @Test func theDemoShellReadsNoProfile() {
        let command = TerminalCommand.demoShell(home: URL(filePath: "/tmp/demo", directoryHint: .isDirectory))
        #expect(command.arguments == ["-f"])
        #expect(command.argumentZero == nil)
        #expect(command.folder.path == "/tmp/demo")
        #expect(command.environment["HOME"] == "/tmp/demo")
        #expect(command.environment["USER"] == "demo")
        #expect(command.environment["SSH_AUTH_SOCK"] == nil)
    }

    @Test func thisUsersAccountHasAShellThatRuns() {
        let account = UserAccount.current
        #expect(!account.name.isEmpty)
        #expect(FileManager.default.isExecutableFile(atPath: account.shell))
        #expect(FileManager.default.fileExists(atPath: account.home))
    }

    @Test func aMissingShellIsReplaced() {
        #expect(UserAccount(name: "a", home: "/", shell: "/gone/fish").shell == "/bin/zsh")
        #expect(UserAccount(name: "a", home: "/", shell: "").shell == "/bin/zsh")
        #expect(UserAccount(name: "a", home: "/", shell: "/bin/bash").shell == "/bin/bash")
    }
}

@Suite struct TerminalExitTests {
    func exit(after seconds: Double, code: Int32? = 1, typed: Bool = false) -> TerminalExit {
        TerminalExit(code: code, duration: .seconds(seconds), hadInput: typed)
    }

    @Test func anExitTheUserAskedForIsNormal() {
        #expect(!exit(after: 1, typed: true).isFailedStart)
        #expect(!exit(after: 600, code: 0).isFailedStart)
        #expect(!exit(after: 600).isFailedStart)
    }

    @Test func endingByItselfAtOnceIsAFailedStart() {
        #expect(exit(after: 0.1).isFailedStart)
        #expect(exit(after: 2, code: nil).isFailedStart)
        // A profile with `exit` in it would otherwise close the tab without a word.
        #expect(exit(after: 0.1, code: 0).isFailedStart)
    }

    @Test func theReasonNamesTheCode() {
        #expect(exit(after: 0, code: 127).reason == "exit code 127")
        #expect(exit(after: 0, code: nil).reason == "ended by a signal")
    }
}

@Suite struct TerminalLinkTests {
    @Test(arguments: ["https://example.com/a?b=c", "http://localhost:8080", "HTTPS://EXAMPLE.COM"])
    func webAddressesOpen(text: String) { #expect(webLink(text) != nil) }

    @Test(arguments: ["file:///etc/passwd", "javascript:alert(1)", "ssh://host", "x-apple.systempreferences:a", "example.com",
                      "/tmp/a.command", "http://", "https:example.com", "https://a b.com", "https://a.com/\u{1b}[31m", ""])
    func everythingElseDoesNot(text: String) { #expect(webLink(text) == nil) }
}

@Suite struct TerminalPreferencesTests {
    let defaults = UserDefaults(suiteName: "TerminalPreferencesTests-\(UUID().uuidString)")!

    @Test func withoutSettingsTheStandardOnesApply() {
        let preferences = TerminalPreferences(defaults)
        #expect(preferences.fontSize == 13)
        #expect(!preferences.optionAsMeta)
        #expect(preferences.scrollback == 10_000)
    }

    @Test func settingsAreReadAndKeptInRange() {
        defaults.set(200, forKey: TerminalPreferences.Key.fontSize)
        defaults.set(true, forKey: TerminalPreferences.Key.optionAsMeta)
        defaults.set(-4, forKey: TerminalPreferences.Key.scrollback)
        let preferences = TerminalPreferences(defaults)
        #expect(preferences.fontSize == 32)
        #expect(preferences.optionAsMeta)
        #expect(preferences.scrollback == 0)
    }
}

@Suite struct TerminalTitleTests {
    @Test func aTitleBecomesOneCleanLine() {
        #expect(shortTitle("vim  notes.txt") == "vim notes.txt")
        #expect(shortTitle("a\nb\u{1b}[31m\u{202e}c") == "a b [31m c")
        #expect(shortTitle(" \u{7} ") == nil)
        #expect(shortTitle(String(repeating: "x", count: 5000))?.count == 200)
    }

    @Test func withoutATitleTheFolderNamesTheTab() {
        func title(_ title: String?, _ folder: String?) -> String {
            terminalTabTitle(title: title, folder: folder.map { URL(filePath: $0, directoryHint: .isDirectory) }, home: "/Users/someone")
        }
        #expect(title("make", "/Users/someone/code") == "make")
        #expect(title(nil, "/Users/someone/code") == "code")
        #expect(title(nil, "/Users/someone") == "~")
        #expect(title(nil, "/") == "/")
        #expect(title(nil, nil) == "Terminal")
    }
}
