import Foundation

/// Rule 9: lines whose text is neither copied into a notes file nor shown. Notes files are often
/// committed when the file they point to is not. When in doubt, a line counts as secret: its note still has the number.
enum SecretLines {
    /// Longer lines are packed code or data, where a secret is hard to rule out.
    private static let maxLength = 1000

    /// `line` is in the file at `path`, which may be relative.
    static func mayHoldSecret(_ line: String, in path: String) -> Bool {
        isSecretFile(path) || line.utf8.count > maxLength || patterns.contains {
            line.range(of: $0, options: .regularExpression) != nil
        }
    }

    static func isSecretFile(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        return name.hasPrefix(".env") || names.contains(name) || endings.contains(where: name.hasSuffix)
    }

    private static let names: Set = [".netrc", ".npmrc", ".pgpass", ".pypirc", "id_rsa", "id_dsa", "id_ecdsa", "id_ed25519"]
    private static let endings = [".env", ".pem", ".key", ".p8", ".p12", ".pfx"]

    private static let patterns: [String] = {
        // "key" and the like only at the end of a word, so not in "keyboard" or "author".
        let word = #"(?:(?i:passw|passphrase|passcode|pwd|secret|token|credential|bearer|jwt)|(?i:key|pass|auth|authorization)(?i:s)?(?![a-z]))"#
        return [
            word + #".*[=:"'`]"#,
            "<[^<>]*" + word + "[^<>]*>",
            "--?[A-Za-z0-9-]*" + word + #"[A-Za-z0-9-]*\s+\S"#,
            #"://[^/\s:@]*:[^/\s@]+@"#, // a password in an address
            "-----BEGIN ",
            #"\b(?:sk|pk|rk)[-_][A-Za-z0-9_-]{8}|\b(?:gh[a-z]_|github_pat_|glpat-|xox[a-z]-|AKIA|AIza|eyJ)[A-Za-z0-9_-]{8}"#,
            // Long and mixed, such as a hash or a key without a name.
            #"(?=[A-Za-z0-9_+=-]*[0-9])(?=[A-Za-z0-9_+=-]*[A-Za-z])[A-Za-z0-9_+=-]{32}"#,
            #"^[A-Za-z0-9+/=]{40,}$"#,
        ]
    }()
}
