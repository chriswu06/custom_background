import Foundation
import Observation

/// The list of calls, and who can be called. It reads only while the panel is on screen.
@MainActor @Observable
public final class CallsModel {
    public enum Status: Equatable, Sendable { case loading, ready, unavailable(AppleDatabaseError) }

    /// Someone to call who was found by the search.
    public struct Person: Identifiable, Equatable, Sendable {
        /// Nil for a number that was typed.
        public let name: String?
        public let address: String
        public var id: String { (name ?? "") + "/" + address }
    }

    public private(set) var status = Status.loading
    /// Newest first.
    public private(set) var calls: [Call] = []
    public var onlyMissed = false
    public var search = ""
    public var names = ContactNames.none
    /// A call that couldn't be started.
    public private(set) var problem: String?

    @ObservationIgnored private let source: any CallsSource
    @ObservationIgnored private let dial: (URL, String, Call.Kind) -> Bool
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private var version: Int?
    @ObservationIgnored private var loop: Task<Void, Never>?

    static let limit = 500
    private static let peopleLimit = 8

    /// `dial` hands a link to macOS and says whether an app took it.
    public init(source: any CallsSource, pause: Duration = .seconds(1), dial: @escaping (URL, _ title: String, Call.Kind) -> Bool) {
        self.source = source
        self.pause = pause
        self.dial = dial
    }

    public func run() {
        guard loop == nil else { return }
        loop = Task { [weak self, pause] in
            while !Task.isCancelled {
                await self?.look()
                try? await Task.sleep(for: pause, tolerance: pause / 5)
            }
        }
    }

    public func stop() {
        loop?.cancel()
        loop = nil
    }

    func look() async {
        do throws(AppleDatabaseError) {
            let now = try await source.version()
            guard now != version || status != .ready else { return }
            let found = try await source.calls(limit: Self.limit)
            if found != calls { calls = found }
            version = now
            if status != .ready { status = .ready }
        } catch {
            guard error != .failed || status != .ready else { return }
            status = .unavailable(error)
        }
    }

    // MARK: What is shown

    public var groups: [CallGroup] {
        CallGroup.groups(calls.filter { (!onlyMissed || $0.outcome == .missed) && fits($0) })
    }

    private var words: [Substring] { search.split(separator: " ") }

    private func fits(_ call: Call) -> Bool {
        guard !words.isEmpty else { return true }
        if let digits = CallLink.number(search)?.filter(\.isNumber), call.people.contains(where: { $0.filter(\.isNumber).contains(digits) }) { return true }
        let text = ([call.title(names)] + call.people + call.people.compactMap(names.name)).joined(separator: " ")
        return words.allSatisfy { text.localizedStandardContains($0) }
    }

    /// People from the contacts, and what was typed if it can be called itself.
    public var people: [Person] {
        guard !words.isEmpty else { return [] }
        var found = Array(names.people.lazy.filter { person in self.words.allSatisfy { person.name.localizedStandardContains($0) } }
            .flatMap { person in person.addresses.map { Person(name: person.name, address: $0) } }
            .filter { !Self.kinds($0.address).isEmpty }
            .prefix(Self.peopleLimit))
        let typed = search.trimmingCharacters(in: .whitespaces)
        if !Self.kinds(typed).isEmpty { found.insert(Person(name: names.name(for: typed), address: typed), at: 0) }
        return found
    }

    // MARK: Calling

    /// How someone can be called. Nothing for what isn't a number or email address.
    public static func kinds(_ address: String) -> [Call.Kind] { [.phone, .faceTimeAudio, .faceTimeVideo].filter { CallLink.url($0, address) != nil } }

    public func call(_ address: String, _ kind: Call.Kind) {
        guard let url = CallLink.url(kind, address) else { return }
        problem = dial(url, names.title(for: address), kind) ? nil : "No app on this Mac can start this call."
    }

    public func dismissProblem() { problem = nil }
}
