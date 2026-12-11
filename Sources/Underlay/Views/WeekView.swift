import SwiftUI
import UnderlayCore

/// Placeholder: shows the visible week's range. Replaced by the real week view in a later task.
struct WeekView: View {
    let store: CalendarStore

    var body: some View {
        Text(rangeText)
            .font(.title2)
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var rangeText: String {
        let end = Calendar.current.date(byAdding: .day, value: 6, to: store.weekStart) ?? store.weekStart
        return (store.weekStart..<end).formatted(.interval.day().month(.abbreviated).year())
    }
}
