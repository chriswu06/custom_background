import CoreLocation
import UnderlayCore
import WebKit

/// Where this Mac is. macOS asks the user the first time, and shows its arrow in the menu bar while it looks.
@MainActor
final class MacLocation: NSObject, CLLocationManagerDelegate {
    static let shared = MacLocation()

    enum Failure: LocalizedError {
        case notAllowed, notFound

        var errorDescription: String? {
            switch self {
            case .notAllowed: "Underlay may not see where this Mac is. Allow it in System Settings → Privacy & Security → Location Services."
            case .notFound: "macOS couldn’t tell where this Mac is. Is Wi-Fi on?"
            }
        }
    }

    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocation, any Error>] = []
    private var limit: Task<Void, Never>?

    var status: CLAuthorizationStatus { manager.authorizationStatus }

    private override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.delegate = self
    }

    func find() async throws -> CLLocation {
        if let last = manager.location, last.timestamp.timeIntervalSinceNow > -120, status == .authorizedAlways { return last }
        return try await withCheckedThrowingContinuation { next in
            waiting.append(next)
            guard waiting.count == 1 else { return }
            if status == .notDetermined { manager.requestWhenInUseAuthorization() } else { look() }
        }
    }

    /// With its name, which Apple looks up. The place is saved, and to a kilometer is enough for the weather.
    func findPlace() async throws -> WeatherPlace {
        let location = try await find()
        let found = try? await CLGeocoder().reverseGeocodeLocation(location).first
        return WeatherPlace(name: found?.locality ?? found?.subAdministrativeArea ?? found?.name ?? "Here", region: found?.administrativeArea, country: found?.country,
                            latitude: rough(location.coordinate.latitude), longitude: rough(location.coordinate.longitude))
    }

    private func rough(_ degrees: Double) -> Double { (degrees * 100).rounded() / 100 }

    private func look() {
        guard status == .authorizedAlways else { return finish(.failure(Failure.notAllowed)) }
        manager.requestLocation()
        limit = Task {
            try? await Task.sleep(for: .seconds(20))
            if !Task.isCancelled { finish(.failure(Failure.notFound)) }
        }
    }

    private func finish(_ result: Result<CLLocation, any Error>) {
        limit?.cancel()
        let waiting = waiting
        self.waiting = []
        waiting.forEach { $0.resume(with: result) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { if !waiting.isEmpty, status != .notDetermined { look() } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        MainActor.assumeIsolated { finish(.success(last)) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        let isRefused = (error as? CLError)?.code == .denied
        MainActor.assumeIsolated { finish(.failure(isRefused ? Failure.notAllowed : .notFound)) }
    }
}

/// Answers a site's question where the Mac is. macOS itself has no way for that in pages inside of other apps. Only the host
/// that the site names gets an answer, and only in its main frame.
final class PageLocation: NSObject, WKScriptMessageHandlerWithReply {
    private static let name = "underlayLocation"
    private let site: WebSite

    private init(_ site: WebSite) { self.site = site }

    @MainActor static func add(to configuration: WKWebViewConfiguration, for site: WebSite) {
        guard site.usesLocation else { return }
        let controller = configuration.userContentController
        controller.addScriptMessageHandler(PageLocation(site), contentWorld: .page, name: name)
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        let origin = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, site.mayAskForLocation(scheme: origin.protocol, host: origin.host) else { return (nil, "Not allowed") }
        do {
            let found = try await MacLocation.shared.find()
            return ([found.coordinate.latitude, found.coordinate.longitude, found.horizontalAccuracy], nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    private static let script = """
        (() => {
            const handler = window.webkit.messageHandlers.\(name);
            const get = (found, failed) => {
                handler.postMessage(null).then(
                    at => found({ coords: { latitude: at[0], longitude: at[1], accuracy: at[2], altitude: null, altitudeAccuracy: null, heading: null, speed: null },
                                  timestamp: Date.now() }),
                    error => failed && failed({ code: 1, message: String(error), PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 }));
            };
            const watches = new Map();
            let last = 0;
            const geolocation = {
                getCurrentPosition: get,
                watchPosition: (found, failed) => {
                    get(found, failed);
                    watches.set(++last, setInterval(get, 60000, found, failed));
                    return last;
                },
                clearWatch: id => { clearInterval(watches.get(id)); watches.delete(id); },
            };
            Object.defineProperty(navigator, 'geolocation', { configurable: true, get: () => geolocation });
            const query = navigator.permissions && navigator.permissions.query.bind(navigator.permissions);
            if (query) {
                navigator.permissions.query = what => what && what.name === 'geolocation'
                    ? Promise.resolve({ name: 'geolocation', state: 'granted', onchange: null, addEventListener() {}, removeEventListener() {} }) : query(what);
            }
        })();
        """
}
