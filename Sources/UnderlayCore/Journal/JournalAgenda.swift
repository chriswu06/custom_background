import Foundation
import Observation

/// The events and tasks beside an entry. They are only looked at, never put into the file.
@MainActor @Observable
public final class JournalAgenda {
    /// Nil until something has been loaded for the day.
    public private(set) var shown: DayAgenda?
    public private(set) var isLoading = false
    /// The last loading failed; `shown` may still be there from before.
    public private(set) var didFail = false

    @ObservationIgnored private var source: (day: JournalDay, store: ObjectIdentifier)?
    @ObservationIgnored private var generation = 0

    public init() {}

    /// Does nothing but forget without a calendar.
    public func load(_ day: JournalDay, from store: CalendarStore?) async {
        generation += 1
        let started = generation
        if source?.day != day || source?.store != store.map(ObjectIdentifier.init) {
            shown = nil
            didFail = false
            source = store.map { (day, ObjectIdentifier($0)) }
        }
        guard let store else { return isLoading = false }
        isLoading = true
        let result: Result<DayAgenda, any Error>
        do {
            result = .success(try await store.agenda(for: day.start(in: store.geometry.calendar)))
        } catch {
            result = .failure(error)
        }
        guard started == generation else { return }
        isLoading = false
        switch result {
        case .success(let agenda):
            shown = agenda
            didFail = false
        case .failure(let error):
            if !(error is CancellationError || Task.isCancelled) { didFail = true }
        }
    }
}
