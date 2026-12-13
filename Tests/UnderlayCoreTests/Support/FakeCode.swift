import Foundation

/// Stands in for VS Code's `code`, because the real one needs the user's agreement to Microsoft's terms.
/// It prints and answers what VS Code 1.150's `code serve-web` does (cli/src/commands/serve_web.rs).
struct FakeCode {
    /// `mode.json` beside it changes what it does.
    struct Mode: Codable {
        /// How many requests find the server still downloading.
        var downloads = 0
        /// Answer every request with this error.
        var error: String?
        /// Print this and end instead of starting.
        var exit: String?
        /// Never get as far as listening.
        var hangs = false
    }

    struct Start: Decodable {
        let pid: pid_t
        /// A process it started, as the real one does.
        let child: pid_t
        let arguments: [String]
        let environment: [String: String]
        let token: String?

        func value(of flag: String) -> String? {
            arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        }
    }

    let folder: URL
    var command: URL { folder.appending(path: "code") }

    init(in folder: URL, mode: Mode = Mode()) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(Self.script.utf8).write(to: command)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: command.path)
        try use(mode)
    }

    func use(_ mode: Mode) throws {
        try JSONEncoder().encode(mode).write(to: folder.appending(path: "mode.json"))
    }

    /// Every time it was started.
    var starts: [Start] {
        let lines = (try? String(contentsOf: folder.appending(path: "starts.jsonl"), encoding: .utf8)) ?? ""
        return lines.split(separator: "\n").compactMap { try? JSONDecoder().decode(Start.self, from: Data($0.utf8)) }
    }

    static let script = #"""
        #!/usr/bin/python3 -I
        import http.server, json, os, subprocess, sys, urllib.parse
        here = os.path.dirname(os.path.abspath(__file__))
        args = sys.argv[1:]
        value = lambda flag: args[args.index(flag) + 1] if flag in args else None
        mode = json.load(open(here + "/mode.json"))
        token = open(value("--connection-token-file")).read().strip() if value("--connection-token-file") else None
        child = subprocess.Popen(["/bin/sleep", "1000"])
        with open(here + "/starts.jsonl", "a") as log:
            log.write(json.dumps({"pid": os.getpid(), "child": child.pid, "arguments": args, "environment": dict(os.environ), "token": token}) + "\n")
        say = lambda text: print(text, flush=True)

        say("*\r\n* Visual Studio Code Server\r\n*\r\n* By using the software, you agree to\r\n* the Visual Studio Code Server License Terms (https://aka.ms/vscode-server-license) and\r\n* the Microsoft Privacy Statement (https://privacy.microsoft.com/en-US/privacystatement).\r\n*")
        if "--accept-server-license-terms" not in args:
            sys.exit("Run this command again with --accept-server-license-terms to indicate your agreement.")
        if mode.get("exit"): sys.exit(mode["exit"])
        if mode.get("hangs"): child.wait()

        class Handler(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"
            def log_message(self, *_): pass
            def answer(self, status, body, **headers):
                body = body if isinstance(body, bytes) else body.encode()
                self.send_response(status)
                self.send_header("Content-Length", str(len(body)))
                for name, text in headers.items(): self.send_header(name.replace("_", "-"), text)
                self.end_headers()
                self.wfile.write(body)
            def do_GET(self):
                url = urllib.parse.urlsplit(self.path)
                query = urllib.parse.parse_qsl(url.query)
                given = dict(query).get("tkn")
                cookie = "vscode-tkn=" + token
                if given != token and cookie not in (self.headers.get("Cookie") or ""):
                    return self.answer(403, "Forbidden: missing or invalid connection token", Content_Type="text/plain")
                if url.path == "/log":
                    with open(here + "/page.log", "a") as log: log.write(dict(query)["m"] + "\n")
                    return self.answer(200, "")
                if url.path == "/file":
                    return self.answer(200, "made by the server\n", Content_Type="application/octet-stream", Content_Disposition='attachment; filename="notes.txt"')
                if mode["downloads"] > 0:
                    mode["downloads"] -= 1
                    return self.answer(202, "The latest version of the Visual Studio Code Server is downloading, please wait a moment...<script>setTimeout(()=>location.reload(),1500)</script>", Content_Type="text/html")
                if mode.get("error"): return self.answer(500, "Error serving request: " + mode["error"])
                if given:
                    rest = urllib.parse.urlencode([pair for pair in query if pair[0] != "tkn"])
                    return self.answer(302, "", Location="/" + ("?" + rest if rest else ""), Set_Cookie=cookie + "; Max-Age=604800; SameSite=Lax")
                page = here + "/page.html"
                self.answer(200, open(page, "rb").read() if os.path.exists(page) else "<h1>The editor</h1>", Content_Type="text/html; charset=utf-8")

        class Server(http.server.ThreadingHTTPServer):
            daemon_threads = True
        try: server = Server((value("--host"), int(value("--port"))), Handler)
        except OSError as error: sys.exit("could not start server on the given host/port: " + str(error))
        say("Web UI available at http://127.0.0.1:%d?tkn=%s" % (server.server_address[1], token))
        server.serve_forever()
        """#
}
