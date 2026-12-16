import SwiftUI
import UnderlayCore

struct EventBlockView: View {
    enum Style {
        case timed(height: CGFloat)
        case allDay
    }

    let event: CalendarEvent
    let store: CalendarStore
    let style: Style
    /// The preview of a drag always shows the whole time range.
    var isGhost = false
    @Environment(LeaveByModel.self) private var leaveBy: LeaveByModel?
    /// The block's width, for whether its title may wrap.
    @State private var width = CGFloat.infinity

    var body: some View {
        let color = Color(hex: store.colorHex(for: event))
        let needsAction = event.myResponse == .needsAction
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        label
            .padding(.leading, needsAction ? 5 : 7)
            .padding(.trailing, 4)
            .padding(.vertical, inset)
            // minHeight 0 keeps the block at the height it is given when its text is taller.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity,
                   alignment: isTwoLine ? .topLeading : .leading)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
            .foregroundStyle(textColor)
            .background {
                if needsAction {
                    shape.strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                } else {
                    // A piece of colored glass: lit from above, with a firmer bar of its color at the left.
                    shape.fill(LinearGradient(colors: [color.opacity(0.97), color.opacity(0.8)], startPoint: .top, endPoint: .bottom))
                        .overlay(alignment: .top) {
                            LinearGradient(colors: [.white.opacity(0.26), .clear], startPoint: .top, endPoint: .bottom).frame(maxHeight: 14)
                        }
                        .overlay(alignment: .leading) { Rectangle().fill(color).overlay(Color.black.opacity(0.28)).frame(width: 3) }
                        .overlay { shape.strokeBorder(.white.opacity(0.3), lineWidth: 1) }
                }
            }
            .clipShape(shape)
            .background { if !needsAction, !isGhost { shape.fill(color.opacity(0.5)).blur(radius: 4).offset(y: 2) } }
            .opacity(event.myResponse == .declined ? 0.45 : 1)
            .contentShape(shape)
    }

    /// The text of a timed event stays in view while the start of its block is scrolled away. Otherwise an
    /// event that starts shortly before the hour the grid opens at shows its time without its title.
    @ViewBuilder private var label: some View {
        if case .timed(let height) = style {
            let inset = inset, isTwoLine = isTwoLine
            content.visualEffect { text, proxy in
                let free = height - proxy.size.height
                return text.offset(y: BlockLabel.offset(
                    top: proxy.frame(in: .named(TimeGridView.viewportSpace)).minY - inset,
                    room: isTwoLine ? free - inset * 2 : free / 2))
            }
        } else {
            content
        }
    }

    private var inset: CGFloat { isTwoLine ? 2 : 0 }

    @ViewBuilder private var content: some View {
        switch style {
        case .allDay:
            Text(event.displayTitle).font(.meta.weight(.medium)).lineLimit(1)
        case .timed where !isTwoLine:
            HStack(spacing: 4) {
                Text(event.displayTitle).font(.meta.weight(.semibold)).lineLimit(1)
                    .layoutPriority(isGhost ? 0 : 1)
                if isGhost {
                    Text(timeRange).font(.meta).opacity(0.85).lineLimit(1).layoutPriority(1)
                } else {
                    // The whole time or none: "0" of "09:00" says nothing.
                    ViewThatFits(in: .horizontal) {
                        Text(startTime).font(.meta).opacity(0.85).fixedSize()
                        Color.clear.frame(width: 0, height: 0)
                    }
                }
                if let note {
                    ViewThatFits(in: .horizontal) {
                        noteLabel(note, note.time(in: store.geometry))
                        Color.clear.frame(width: 0, height: 0)
                    }
                }
            }
        case .timed:
            VStack(alignment: .leading, spacing: 0) {
                Text(event.displayTitle).font(.meta.weight(.semibold)).lineLimit(note != nil && !hasRoom || !wordsFit ? 1 : 2)
                // In a narrow column the start alone, rather than a range cut off as "10:0…".
                ViewThatFits(in: .horizontal) {
                    Text(timeRange).fixedSize()
                    Text(startTime).fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }
                .font(.meta).opacity(0.85)
                if let note {
                    let time = note.time(in: store.geometry)
                    // In a narrow column the time to leave is what has to stay.
                    ViewThatFits(in: .horizontal) {
                        noteLabel(note, "\(time) · \(note.way)")
                        noteLabel(note, time)
                        noteLabel(note, note.isDue ? "Now" : note.leave.formatted(store.geometry.dateStyle.hour().minute()))
                    }
                }
            }
        }
    }

    private var note: LeaveByModel.Note? { isGhost ? nil : leaveBy?.note(for: event) }

    private func noteLabel(_ note: LeaveByModel.Note, _ text: String) -> some View {
        Text("\(Image(systemName: leaveBy?.mode.symbolName ?? "car.fill")) \(text)")
            .font(.meta.weight(note.isDue ? .bold : .medium)).lineLimit(1)
            .contentShape(.rect)
            .onTapGesture { if let route = leaveBy?.route(to: event) { leaveBy?.openRoute(route) } }
            .help("Show the route")
            .accessibilityLabel("\(note.time(in: store.geometry)), \(note.way)")
            .accessibilityAddTraits(.isLink)
    }

    /// Whether each word of the title fits the block's width. In a narrow column a word would otherwise be split over two lines, as
    /// "Desig" and "n review"; then the title has one line that ends in "…".
    private var wordsFit: Bool {
        let room = width - (event.myResponse == .needsAction ? 5 : 7) - 4
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let widest = event.displayTitle.split(whereSeparator: \.isWhitespace)
            .map { (String($0) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return widest <= room
    }

    /// Whether a title of two lines leaves enough for the two lines below it.
    private var hasRoom: Bool {
        if case .timed(let height) = style { return height >= WeekMetrics.fourLineBlockHeight }
        return false
    }

    /// The calendar's own text color; white if it has none. A dashed event has no fill, so it uses
    /// the primary color to stay readable.
    private var textColor: Color {
        if event.myResponse == .needsAction { return .primary }
        guard let hex = store.calendar(for: event)?.foregroundColor else { return .white }
        return Color(hex: hex)
    }

    private var isTwoLine: Bool {
        if case .timed(let height) = style { return height >= WeekMetrics.twoLineBlockHeight }
        return false
    }

    private var startTime: String {
        event.start.resolvedDate(in: store.geometry.calendar).formatted(store.geometry.dateStyle.hour().minute())
    }

    private var timeRange: String {
        let geometry = store.geometry
        let start = event.start.resolvedDate(in: geometry.calendar)
        let end = event.end.resolvedDate(in: geometry.calendar)
        // An interval that crosses midnight would spell out both dates, which does not fit a block.
        guard geometry.calendar.isDate(start, inSameDayAs: end) else {
            let time = geometry.dateStyle.hour().minute()
            return "\(start.formatted(time)) – \(end.formatted(time))"
        }
        return (start..<max(start, end)).formatted(geometry.intervalStyle.hour().minute())
    }
}
