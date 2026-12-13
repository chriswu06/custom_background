import Darwin
import Foundation

/// The user as the system's user database has them. The environment may say something else, such as
/// the shell of the program that started Underlay.
public struct UserAccount: Equatable, Sendable {
    public let name: String
    public let home: String
    /// The login shell, or zsh if that can't run.
    public let shell: String

    public init(name: String, home: String, shell: String) {
        self.name = name
        self.home = home
        self.shell = FileManager.default.isExecutableFile(atPath: shell) ? shell : "/bin/zsh"
    }

    public static var current: UserAccount {
        var entry = passwd()
        var found: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: 16_384)
        guard getpwuid_r(getuid(), &entry, &buffer, buffer.count, &found) == 0, found != nil else {
            return UserAccount(name: NSUserName(), home: NSHomeDirectory(), shell: "")
        }
        return UserAccount(name: String(cString: entry.pw_name), home: String(cString: entry.pw_dir),
                           shell: String(cString: entry.pw_shell))
    }
}
