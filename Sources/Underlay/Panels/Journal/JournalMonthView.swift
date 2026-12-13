import SwiftUI
import UnderlayCore

/// A small month to pick a day from. Days with an entry have a dot.
struct JournalMonthView: View {
    let store: JournalStore
    let geometry: WeekGeometry
    let close: () -> Void
    @State private var month: JournalMonth

    private static let cell = CGSize(width: 30, height: 30)

    init(store: JournalStore, geometry: WeekGeometry, close: @escaping () -> Void) {
        self.store = store
        self.geometry = geometry
        self.close = close
        _month = State(initialValue: JournalMonth(containing: store.day, calendar: geometry.calendar))
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(month.start.formatted(geometry.dateStyle.month(.wide).year())).font(.headline).padding(.leading, 6)
                Spacer()
                step("Previous month", "chevron.left", -1)
                step("Next month", "chevron.right", 1)
            }
            HStack(spacing: 0) {
                ForEach(month.weekdays.indices, id: \.self) { index in
                    Text(month.weekdays[index]).font(.caption2).foregroundStyle(.secondary).frame(width: Self.cell.width)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                // Always six rows, so that the arrows stay in place.
                ForEach(0..<6, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            if row < month.weeks.count, let cell = month.weeks[row][column] {
                                button(cell)
                            } else {
                                Color.clear.frame(width: Self.cell.width, height: Self.cell.height)
                            }
                        }
                    }
                }
            }
        }
        .padding(12)
        .fixedSize()
    }

    private func step(_ title: String, _ symbol: String, _ months: Int) -> some View {
        Button { month = month.adding(months: months) } label: {
            Image(systemName: symbol).frame(width: 24, height: 20).contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityLabel(title)
    }

    private func button(_ cell: JournalMonth.Cell) -> some View {
        let isShown = cell.day == store.day, isToday = cell.day == store.today, hasEntry = store.days.contains(cell.day)
        let date = cell.day.start(in: geometry.calendar).formatted(geometry.dateStyle.weekday(.wide).month(.wide).day().year())
        return Button {
            store.show(cell.day)
            close()
        } label: {
            Text(cell.number, format: .number.grouping(.never))
                .font(.callout.weight(isToday ? .bold : .regular))
                .foregroundStyle(isShown ? Color.white : isToday ? .accentColor : .primary)
                .frame(width: Self.cell.width, height: Self.cell.height)
                .background { if isShown { Circle().fill(Color.accentColor).padding(1) } }
                .overlay(alignment: .bottom) {
                    if hasEntry {
                        Circle().fill(isShown ? Color.white : .accentColor).frame(width: 4, height: 4).padding(.bottom, 4)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(date)\(isToday ? ", today" : "")\(hasEntry ? ", has an entry" : "")")
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}
