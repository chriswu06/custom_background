import Foundation

/// `code` in Underlay's own terminal: with a folder it opens Underlay's VS Code panel, and `code --vscode …` is VS Code's
/// own command. The shell gets a function of that name, so other terminals and scripts are not affected.
///
/// The function asks through an escape sequence. Any text in the terminal could contain one, such as a file from the
/// internet, so it has to come with a key that only this terminal's shell knows.
public struct CodeCommand: Equatable, Sendable {
    public enum Request: Equatable, Sendable {
        /// Only the panel, with what is open there.
        case show
        /// A folder or `.code-workspace` file.
        case open(String)
    }

    /// The number of the escape sequence (OSC), unused by others.
    public static let messageNumber = 7717

    let key: String

    public init() { self.init(key: (UUID().uuidString + UUID().uuidString).replacing("-", with: "")) }

    init(key: String) { self.key = key }

    /// What a message says, or nil if it isn't from this terminal's shell.
    public func request(in message: ArraySlice<UInt8>) -> Request? {
        let parts = message.split(separator: UInt8(ascii: ";"), omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].elementsEqual(key.utf8) else { return nil }
        if parts[1].isEmpty { return .show }
        guard let data = Data(base64Encoded: Data(parts[1])), let path = String(data: data, encoding: .utf8), path.hasPrefix("/") else { return nil }
        return .open(path)
    }

    /// The same command with the function in its shell. Only zsh, the Mac's standard, can be prepared without changing the user's files.
    /// `scripts` is where `writeScripts` put them.
    public func prepare(_ command: TerminalCommand, scripts: URL) -> TerminalCommand {
        guard command.executable.lastPathComponent == "zsh" else { return command }
        var result = command
        result.environment["ZDOTDIR"] = scripts.path
        result.environment["UNDERLAY_CODE_KEY"] = key
        return result
    }

    public static func writeScripts(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data(zshenv.utf8).write(to: folder.appending(path: ".zshenv"), options: .atomic)
    }

    /// zsh reads this first and, because `ZDOTDIR` is unset again, everything else from where it always does.
    private static let zshenv = #"""
        # Written by Underlay for the shells in its Terminal panel. Changes here are lost.
        unset ZDOTDIR
        typeset -g _underlay_key="$UNDERLAY_CODE_KEY"
        unset UNDERLAY_CODE_KEY

        # Runs once, before the first prompt, when the user's own files have been read.
        _underlay_code() {
          precmd_functions=(${precmd_functions:#_underlay_code})
          unfunction _underlay_code
          (( $+functions[code] )) && return
          functions[code]='
            if [[ "$1" == --vscode ]]; then
              shift
              command code "$@"
            elif [[ ! -t 1 ]] || (( $# > 1 )); then
              command code "$@"
            elif (( $# == 0 )); then
              printf "\e]7717;%s;\a" "$_underlay_key"
            elif [[ -d "$1" || ( -f "$1" && "$1" == *.code-workspace ) ]]; then
              printf "\e]7717;%s;%s\a" "$_underlay_key" "$(print -rn -- "${1:a}" | /usr/bin/base64)"
            else
              command code "$@"
            fi'
        }
        [[ -o interactive ]] && precmd_functions+=(_underlay_code)

        [[ -r ~/.zshenv ]] && source ~/.zshenv

        """#
}
