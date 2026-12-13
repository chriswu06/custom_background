import Foundation
import Security

/// The files of one start of the server: its secret, and whose server it is. They stay for as long as
/// it runs, because the server reads the secret again whenever it starts another part of itself.
struct VSCodeServerRun {
    struct Owner: Codable, Equatable {
        let id: pid_t
        let started: Int64

        static var current: Owner { Owner(id: getpid(), started: VSCodeProcessTable.entry(getpid())?.started ?? 0) }
        var isAlive: Bool { VSCodeProcessTable.entry(id)?.started == started }
    }

    let folder: URL
    let token: String
    var tokenFile: URL { folder.appending(path: Self.tokenName) }

    static let tokenFileFlag = "--connection-token-file"
    private static let tokenName = "token"
    private static let ownerName = "owner.json"

    init(in runs: URL, owner: Owner = .current) throws {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw CocoaError(.featureUnsupported) }
        token = Data(bytes).base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
        folder = runs.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for (name, data) in [(Self.ownerName, try JSONEncoder().encode(owner)), (Self.tokenName, Data(token.utf8))] {
            guard files.createFile(atPath: folder.appending(path: name).path(percentEncoded: false), contents: data,
                                   attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        }
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }

    /// Ends servers whose Underlay crashed or was killed. They are recognized by the path of their own
    /// token file among their arguments, which no other program has.
    static func endLeftovers(in runs: URL) {
        let folders = (try? FileManager.default.contentsOfDirectory(at: runs, includingPropertiesForKeys: nil)) ?? []
        let stale = folders.filter { folder in
            let owner = (try? Data(contentsOf: folder.appending(path: ownerName)))
                .flatMap { try? JSONDecoder().decode(Owner.self, from: $0) }
            return owner?.isAlive != true
        }
        guard !stale.isEmpty else { return }
        let tokenFiles = Set(stale.map { $0.appending(path: tokenName).resolvingSymlinksInPath().path(percentEncoded: false) })
        var groups = Set<pid_t>()
        for entry in VSCodeProcessTable.all() where entry.group != getpgrp() {
            let arguments = VSCodeProcessTable.arguments(of: entry.id)
            guard let flag = arguments.firstIndex(of: tokenFileFlag), flag + 1 < arguments.count else { continue }
            if tokenFiles.contains(URL(filePath: arguments[flag + 1]).resolvingSymlinksInPath().path(percentEncoded: false)) {
                groups.insert(entry.group)
            }
        }
        groups.forEach { VSCodeProcess.end(group: $0) }
        stale.forEach { try? FileManager.default.removeItem(at: $0) }
    }
}
