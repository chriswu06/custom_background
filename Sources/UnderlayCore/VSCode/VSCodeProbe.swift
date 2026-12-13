import Foundation

/// Asks the server for its first page. That is also what makes it download and start the editor.
enum VSCodeProbe {
    enum Answer: Equatable {
        case ready
        case downloading
        case failed(String)
    }

    static func ask(_ address: VSCodeAddress) async -> Answer {
        var request = URLRequest(url: address.url(opening: nil))
        // It answers only when the editor runs, which can take a while after a restart of the Mac.
        request.timeoutInterval = 180
        do {
            let (data, response) = try await URLSession.underlay.data(for: request, delegate: NoRedirects())
            switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
            case 202: return .downloading
            case 200..<400: return .ready
            case let status:
                let text = String(decoding: data.prefix(500), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                return .failed(text.isEmpty ? "The server answered with error \(status)." : text)
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// The editor's page, where the redirect leads, is for the web view.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}
