import Foundation
import Testing
@testable import UnderlayCore

@Suite struct VSCodeRulesTests {
    let address = VSCodeAddress(port: 41234, token: "secret-token")

    func decide(_ url: String, main: Bool = true, clicked: Bool = false) -> VSCodeWebRules.Decision {
        VSCodeWebRules(port: 41234).decide(URL(string: url)!, isMainFrame: main, isClick: clicked)
    }

    // MARK: Addresses

    @Test func theAddressCarriesTheTokenAndTheFolder() {
        #expect(address.url(opening: nil).absoluteString == "http://127.0.0.1:41234/?tkn=secret-token")
        #expect(address.url(opening: "/Users/a/My Project+1 & more").absoluteString
            == "http://127.0.0.1:41234/?tkn=secret-token&folder=/Users/a/My%20Project%2B1%20%26%20more")
        #expect(address.url(opening: "/a/b.code-workspace").absoluteString
            == "http://127.0.0.1:41234/?tkn=secret-token&workspace=/a/b.code-workspace")
    }

    @Test func thePageTellsWhatItHasOpen() {
        func opened(_ query: String) -> VSCodeAddress.Opened? { VSCodeAddress.opened(in: URL(string: "http://127.0.0.1:1/" + query)!) }
        #expect(opened("?folder=/Users/a/My%20Project%2B1") == .item("/Users/a/My Project+1"))
        #expect(opened("?workspace=/a/b.code-workspace") == .item("/a/b.code-workspace"))
        // The server sends the first address on in this spelling.
        #expect(opened("?folder=%2FUsers%2Fa%2FMy+Project%2B1") == .item("/Users/a/My Project+1"))
        #expect(opened("?ew=true") == .nothing)
        #expect(opened("?folder=vscode-remote://127.0.0.1:1/Users/a") == .item("/Users/a"))
        #expect(opened("") == nil)
        #expect(opened("?folder=github://x/y") == nil)
    }

    // MARK: What may load

    @Test func onlyTheServersOwnPagesLoadInTheWindow() {
        #expect(decide("http://127.0.0.1:41234/?folder=/a") == .load)
        for other in ["http://127.0.0.1:41235/", "https://127.0.0.1:41234/", "http://localhost:41234/", "https://example.com/a"] {
            #expect(decide(other) == .openOutside(URL(string: other)!))
        }
        #expect(decide("http://127.0.0.1:41234@example.com/") == .openOutside(URL(string: "http://127.0.0.1:41234@example.com/")!))
        #expect(decide("mailto:a@example.com") == .openOutside(URL(string: "mailto:a@example.com")!))
    }

    @Test func otherKindsOfLinkAreRefusedByName() {
        #expect(decide("file:///etc/passwd") == .refuse("file"))
        #expect(decide("vscode://extension/x") == .refuse("vscode"))
        #expect(decide("javascript:alert(1)") == .refuse("javascript"))
        #expect(decide("data:text/html,x") == .refuse("data"))
    }

    @Test func framesMayAlsoUseVSCodesOwnSandboxPages() {
        for url in ["http://127.0.0.1:41234/frame", "https://abc123.vscode-cdn.net/stable/x", "about:blank", "about:srcdoc",
                    "data:text/html,x", "blob:http://127.0.0.1:41234/1-2", "blob:https://abc123.vscode-cdn.net/1-2"] {
            #expect(decide(url, main: false) == .load, "\(url)")
        }
        for url in ["https://vscode-cdn.net.example.com/", "http://abc.vscode-cdn.net/", "https://example.com/",
                    "blob:https://example.com/1", "file:///etc/passwd"] {
            #expect(decide(url, main: false) == .refuse(nil), "\(url)")
        }
        #expect(decide("https://example.com/", main: false, clicked: true) == .openOutside(URL(string: "https://example.com/")!))
    }

    // MARK: Output

    @Test func theOutputGivesThePortButNeverTheToken() {
        var output = VSCodeServerOutput(secret: "secret-token")
        output.add(Data("*\r\n* Visual Studio Code Server\r\n*\r\nWeb UI avail".utf8))
        #expect(output.port == nil)
        output.add(Data("able at http://127.0.0.1:41234?tkn=secret-token\n".utf8))
        #expect(output.port == 41234)
        #expect(output.lastLines == ["Web UI available at http://127.0.0.1:41234?tkn=…"])
    }

    @Test func theOutputKeepsTheEndAndAnUnfinishedLine() {
        var output = VSCodeServerOutput(secret: "s")
        for number in 1...100 { output.add(Data("line \(number)\n".utf8)) }
        output.add(Data("error: no newline".utf8))
        #expect(output.lastLines.count == VSCodeServerOutput.limit)
        #expect(output.lastLines.last == "error: no newline")
        #expect(output.port == nil)
    }

    @Test func charactersSplitBetweenTwoReadsSurvive() {
        var output = VSCodeServerOutput(secret: "s")
        let bytes = Data("é\n".utf8)
        output.add(bytes.prefix(1))
        output.add(bytes.dropFirst(1))
        #expect(output.lastLines == ["é"])
    }

    // MARK: Port

    @Test func theSavedPortIsKeptWhileItIsFree() {
        #expect(VSCodePort.choose(saved: 40000, isFree: { $0 == 40000 }, random: { 41000 }) == .init(number: 40000, isTemporary: false))
        #expect(VSCodePort.choose(saved: 40000, isFree: { _ in false }, random: { 41000 }) == .init(number: 0, isTemporary: true))
    }

    @Test func theFirstPortIsAFreeOneOutsideTheRangeMacOSGivesAway() {
        var tries = [40001, 40002]
        #expect(VSCodePort.choose(saved: nil, isFree: { $0 == 40002 }, random: { tries.removeFirst() }) == .init(number: 40002, isTemporary: false))
        #expect(!VSCodePort.range.contains(49152))
        #expect(VSCodePort.choose(saved: nil, isFree: { _ in false }, random: { 40001 }) == .init(number: 0, isTemporary: true))
        #expect(VSCodePort.choose(saved: 80, isFree: { _ in true }, random: { 40001 }).number == 40001)
    }

    @Test func aPortInUseIsNotFree() throws {
        let listener = try ListeningSocket()
        #expect(!VSCodePort.isFree(listener.port))
        listener.close()
        #expect(VSCodePort.isFree(listener.port))
    }
}

/// A socket on 127.0.0.1 that only listens.
struct ListeningSocket {
    let port: Int
    private let descriptor: Int32

    init() throws {
        descriptor = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let fd = descriptor
        let result = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                bind(fd, socketAddress, length) == 0 && listen(fd, 1) == 0 && getsockname(fd, socketAddress, &length) == 0
            }
        }
        guard result else { throw POSIXError(.EADDRINUSE) }
        port = Int(UInt16(bigEndian: address.sin_port))
    }

    func close() { Darwin.close(descriptor) }
}
