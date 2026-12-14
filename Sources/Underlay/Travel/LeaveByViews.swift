import SwiftUI
import UnderlayCore

extension TravelMode {
    var symbolName: String {
        switch self {
        case .driving: "car.fill"
        case .walking: "figure.walk"
        case .transit: "tram.fill"
        }
    }
}

extension LeaveByModel.Note {
    /// "Leave by 2:15 PM"
    func time(in geometry: WeekGeometry) -> String {
        isDue ? "Leave now" : "Leave by \(leave.formatted(geometry.dateStyle.hour().minute()))"
    }
}

/// When to leave, in the details of an event.
struct LeaveByRow: View {
    let event: CalendarEvent
    let model: LeaveByModel
    let geometry: WeekGeometry
    let close: () -> Void

    var body: some View {
        if let note = model.note(for: event), let start = model.start {
            VStack(alignment: .leading, spacing: 3) {
                Button {
                    guard let route = model.route(to: event) else { return }
                    close()
                    model.openRoute(route)
                } label: {
                    Label("\(note.time(in: geometry)) · \(note.way)", systemImage: model.mode.symbolName)
                }
                .help("Show the route")
                Text("From \(start.fullName) to \(note.place.fullName)")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        } else if model.start == nil, LeaveByModel.hasPlace(event) {
            Button("Show when to leave…") {
                close()
                model.openSettings()
            }
            .buttonStyle(.link)
        }
    }
}

/// The calendar's own settings.
struct LeaveBySettings: View {
    let model: LeaveByModel
    @State private var text = ""
    @State private var found: [TravelPlace]?
    @State private var problem: String?
    @State private var isSearching = false

    var body: some View {
        Section {
            if let start = model.start {
                LabeledContent("Leaving from") { Text(start.fullName).multilineTextAlignment(.trailing).textSelection(.enabled) }
                Picker("Travel by", selection: Bindable(model).mode) {
                    ForEach(TravelMode.allCases) { Text($0.title).tag($0) }
                }
                if let problem = model.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                Button("Turn Off") { model.start = nil }
            } else {
                HStack {
                    TextField("Leaving from", text: $text, prompt: Text("Your address")).onSubmit(search)
                    if isSearching { ProgressView().controlSize(.small) }
                    Button("Search", action: search).disabled(isSearching || text.allSatisfy(\.isWhitespace))
                }
                if let problem { Text(problem).foregroundStyle(.red) }
                if let found {
                    if found.isEmpty { Text("Apple Maps doesn’t know this address.").foregroundStyle(.secondary) }
                    ForEach(Array(found.prefix(5).enumerated()), id: \.offset) { _, place in
                        LabeledContent(place.fullName) {
                            Button("Use") {
                                model.start = place
                                (text, self.found) = ("", nil)
                            }
                        }
                    }
                }
            }
        } header: {
            Text("When to leave")
        } footer: {
            SettingsNote("Events in the next 24 hours that have a place show when to leave for them, with the traffic Apple Maps expects. Apple gets this address and the places of those events, and nothing else about them. A click on the note opens the route: a drive in Waze, a walk or public transit in Apple Maps, which then gets both addresses. It is off until you choose an address.")
        }
    }

    private func search() {
        guard !isSearching, !text.allSatisfy(\.isWhitespace) else { return }
        isSearching = true
        Task {
            do {
                (found, problem) = (try await model.search(text), nil)
            } catch {
                (found, problem) = (nil, "Apple Maps hasn’t answered: \(error.localizedDescription)")
            }
            isSearching = false
        }
    }
}
