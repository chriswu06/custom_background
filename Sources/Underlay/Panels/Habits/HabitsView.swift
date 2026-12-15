import SwiftUI
import UnderlayCore

struct HabitsView: View {
    let model: HabitsModel
    let state: HabitsViewState
    let overlay: OverlayState
    @State private var newName = ""
    @FocusState private var isAdding: Bool

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Habits", overlay: overlay) {}
            if let problem = model.problem { ErrorBannerView(message: problem, dismiss: model.dismissProblem) }
            GeometryReader { area in
                let days = model.days(area.size.width > 900 ? 14 : 7)
                ScrollView {
                    VStack(spacing: 8) {
                        if !model.habits.isEmpty { HabitDays(model: model, days: days) }
                        ForEach(Array(model.habits.enumerated()), id: \.element.id) { index, habit in
                            HabitRow(habit: habit, number: index + 1, days: days, model: model, state: state)
                        }
                        if model.habits.isEmpty {
                            HabitsInvitation(canAdd: overlay.isInteractive && model.canChange) { model.add($0) }
                                .padding(.top, 36).padding(.bottom, 10)
                        }
                        if !model.habits.isEmpty || overlay.isInteractive {
                            add.frame(maxWidth: model.habits.isEmpty ? 420 : .infinity)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: PanelMetrics.columnWidth)
                    .frame(maxWidth: .infinity)
                }
            }
            if let deleted = model.deleted {
                HStack {
                    Text("“\(deleted.name)” was deleted.").lineLimit(1)
                    Button("Undo", action: model.undoDelete)
                }
                .padding(.bottom, 12)
            }
        }
        .onChange(of: state.addRequests) { isAdding = true }
    }

    private var add: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus").foregroundStyle(.secondary).frame(width: 26)
            TextField("New habit", text: $newName, prompt: Text(model.habits.isEmpty ? "Or name your own, and press Return" : "New habit"))
                .textFieldStyle(.plain)
                .focused($isAdding)
                .onSubmit {
                    model.add(newName)
                    // What couldn't be saved stays in the field.
                    if model.problem == nil { newName = "" }
                    isAdding = true
                }
                .disabled(!model.canChange)
        }
        .frame(height: 44)
    }
}

/// No habits yet: a week that fills up, and a few to start with.
private struct HabitsInvitation: View {
    let canAdd: Bool
    let add: (String) -> Void

    private static let ideas = ["Read ten pages", "Walk outside", "Stretch", "Drink water", "No phone after ten"]

    var body: some View {
        VStack(spacing: 18) {
            week.accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("Something small, every day").font(.system(size: 22, weight: .semibold, design: .rounded))
                Text("Tick it off on the days you do it. The squares add up to a year, and the streak shows how long it's held.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 400)
            }
            if canAdd {
                // Wrapped by hand: there are only a few.
                VStack(spacing: 8) {
                    HStack(spacing: 8) { ForEach(Self.ideas.prefix(3), id: \.self, content: idea) }
                    HStack(spacing: 8) { ForEach(Self.ideas.dropFirst(3), id: \.self, content: idea) }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Seven days, more of them done toward today.
    private var week: some View {
        let done = [false, true, false, true, true, true, true]
        return HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { day in
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(done[day] ? AnyShapeStyle(PanelID.habits.tint.opacity(0.45 + Double(day) * 0.08)) : AnyShapeStyle(.primary.opacity(0.1)))
                    .frame(width: 26, height: 26)
                    .overlay {
                        if day == 6 { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white) }
                    }
            }
        }
    }

    private func idea(_ name: String) -> some View {
        Button { add(name) } label: {
            Label(name, systemImage: "plus")
                .font(.callout)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().strokeBorder(PanelID.habits.tint.opacity(0.5)))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .help("Add “\(name)”")
    }
}

/// How wide the parts of a row are, the same in all of them.
private enum HabitColumns {
    static let day: CGFloat = 32, cell: CGFloat = 26, end: CGFloat = 40, padding: CGFloat = 14
}

/// The weekdays above the days, in two letters: one isn't enough for Tuesday and Thursday.
private struct HabitDays: View {
    let model: HabitsModel
    let days: [String]

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            ForEach(days, id: \.self) { day in
                Text(Self.name(model.date(day)))
                    .fontWeight(day == model.today ? .bold : .regular)
                    .foregroundStyle(day == model.today ? .primary : .secondary)
                    .frame(width: HabitColumns.day)
            }
            Spacer().frame(width: HabitColumns.end)
        }
        .font(.caption)
        .padding(.horizontal, HabitColumns.padding)
        .accessibilityHidden(true)
    }

    static func name(_ date: Date) -> String { String(date.formatted(.dateTime.weekday(.abbreviated)).prefix(2)) }
}

private struct HabitRow: View {
    let habit: Habit
    let number: Int
    let days: [String]
    let model: HabitsModel
    let state: HabitsViewState
    @State private var newName: String?
    @FocusState private var isRenaming: Bool

    private var isOpen: Bool { state.open.contains(habit.id) }

    var body: some View {
        VStack(spacing: 0) {
            row
            if isOpen { HabitHistory(habit: habit, model: model).padding(.top, 6).padding(.bottom, 14) }
        }
        .padding(.horizontal, HabitColumns.padding)
        .glassCard(12)
        .contentShape(.rect)
        .contextMenu {
            Button(isOpen ? "Hide History" : "Show History", action: toggleHistory)
            Button("Rename") { rename() }
            Button("Move Up") { model.move(habit.id, by: -1) }.disabled(number == 1)
            Button("Move Down") { model.move(habit.id, by: 1) }.disabled(number == model.habits.count)
            Divider()
            Button("Delete", role: .destructive) { model.delete(habit.id) }
        }
        .disabled(!model.canChange)
    }

    private func toggleHistory() {
        withAnimation(.snappy(duration: 0.25)) { if isOpen { state.open.remove(habit.id) } else { state.open.insert(habit.id) } }
    }

    private var row: some View {
        let isDone = model.isDone(habit)
        return HStack(spacing: 0) {
            Button { model.toggle(habit.id) } label: {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                    .contentTransition(.symbolEffect(.replace))
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .help(number <= 8 ? "Done today (\(number))" : "Done today")
            .accessibilityLabel(habit.name)
            .accessibilityValue(isDone ? "done today" : "not done today")
            .padding(.trailing, 12)
            VStack(alignment: .leading, spacing: 2) {
                name
                streak(isDone)
            }
            Spacer(minLength: 12)
            ForEach(days, id: \.self, content: cell)
            Button(action: toggleHistory) {
                Image(systemName: "chevron.down").font(.callout.weight(.semibold)).foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 180 : 0))
                    .frame(width: HabitColumns.end, height: 40, alignment: .trailing).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(isOpen ? "Hide the history" : "Show the history")
            .accessibilityLabel(isOpen ? "Hide the history" : "Show the history")
        }
        .frame(height: 58)
    }

    private func streak(_ isDone: Bool) -> some View {
        let streak = model.streak(habit)
        return HStack(spacing: 4) {
            if streak > 0 {
                Image(systemName: "flame.fill").foregroundStyle(isDone ? AnyShapeStyle(.orange) : AnyShapeStyle(.tertiary))
                Text(streak == 1 ? "1 day" : "\(streak) days in a row").monospacedDigit()
            } else {
                Text(habit.days.isEmpty ? "Not done yet" : "Start again today")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var name: some View {
        if let text = newName {
            TextField("Name", text: Binding { text } set: { newName = $0 })
                .textFieldStyle(.roundedBorder)
                .focused($isRenaming)
                .onSubmit { isRenaming = false }
                .onExitCommand {
                    newName = nil
                }
                .onChange(of: isRenaming) { _, isRenaming in
                    guard !isRenaming, let newName else { return }
                    model.rename(habit.id, to: newName)
                    self.newName = nil
                }
        } else {
            Text(habit.name).font(.title3).lineLimit(1).truncationMode(.tail).onTapGesture(count: 2, perform: rename)
        }
    }

    private func rename() {
        newName = habit.name
        // The field isn't in the window yet.
        Task { isRenaming = true }
    }

    private func cell(_ day: String) -> some View {
        let isDone = habit.days.contains(day), isToday = day == model.today, date = model.date(day)
        return Button { model.toggle(habit.id, on: day) } label: {
            Text(date, format: .dateTime.day()).font(.caption.weight(isDone || isToday ? .semibold : .regular)).monospacedDigit()
                .foregroundStyle(isDone ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .frame(width: HabitColumns.cell, height: HabitColumns.cell)
                .background(isDone ? AnyShapeStyle(Color.green.opacity(isToday ? 1 : 0.75)) : AnyShapeStyle(.primary.opacity(0.07)), in: .rect(cornerRadius: 8))
                .overlay { if isToday { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.4), lineWidth: 1.5).padding(-3) } }
                .frame(width: HabitColumns.day, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(isDone ? "done" : "not done")
    }
}

/// A whole year of one habit, with a column for each week.
private struct HabitHistory: View {
    let habit: Habit
    let model: HabitsModel
    @State private var year: Int?

    private static let gap: CGFloat = 3

    var body: some View {
        let years = model.years(habit), year = min(max(year ?? years.upperBound, years.lowerBound), years.upperBound)
        let weeks = model.weeks(of: year)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 22) {
                number("\(model.count(habit, in: year))", "days in \(String(year))")
                number("\(model.longest(habit))", "longest streak")
                if let share = model.share(habit) { number(share.formatted(.percent.precision(.fractionLength(0))), "of all days since the start") }
                Spacer(minLength: 0)
                if years.count > 1 {
                    HStack(spacing: 4) {
                        step("chevron.left", "The year before", to: year - 1, in: years)
                        Text(String(year)).font(.callout.weight(.semibold)).monospacedDigit()
                        step("chevron.right", "The next year", to: year + 1, in: years)
                    }
                }
            }
            grid(weeks)
        }
    }

    private func number(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(name).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func step(_ symbol: String, _ name: String, to year: Int, in years: ClosedRange<Int>) -> some View {
        Button { self.year = year } label: { Image(systemName: symbol).frame(width: 22, height: 22).contentShape(.rect) }
            .buttonStyle(.plain).disabled(!years.contains(year)).opacity(years.contains(year) ? 1 : 0.3).help(name).accessibilityLabel(name)
    }

    private func grid(_ weeks: [[String?]]) -> some View {
        HStack(alignment: .bottom, spacing: Self.gap) {
            ForEach(weeks.indices, id: \.self) { index in
                VStack(spacing: Self.gap) {
                    ForEach(0..<7, id: \.self) { row in
                        square(weeks[index][row]).overlay(alignment: .trailing) {
                            // Every other weekday has its name, as there is no room for all.
                            if index == 0, row % 2 == 1, let day = weeks[1][row] {
                                Text(HabitDays.name(model.date(day))).font(.system(size: 9)).foregroundStyle(.secondary).fixedSize().offset(x: -18)
                            }
                        }
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let month = month(weeks[index]) { Text(month).font(.system(size: 10)).foregroundStyle(.secondary).fixedSize().offset(y: -16) }
                }
            }
        }
        .padding(.top, 16)
        .padding(.leading, 20)
        .frame(maxWidth: 860)
        .accessibilityElement()
        .accessibilityLabel("Every day of the year, with the done ones marked")
    }

    /// The month that begins in this week.
    private func month(_ week: [String?]) -> String? {
        week.compactMap(\.self).first { $0.hasSuffix("-01") }.map { model.date($0).formatted(.dateTime.month(.abbreviated)) }
    }

    @ViewBuilder private func square(_ day: String?) -> some View {
        let isDone = day.map(habit.days.contains) ?? false, isComing = day.map { $0 > model.today } ?? true
        RoundedRectangle(cornerRadius: 2.5)
            .fill(isDone ? AnyShapeStyle(Color.green.opacity(0.85)) : AnyShapeStyle(.primary.opacity(isComing ? 0.03 : 0.1)))
            .overlay { if day == model.today { RoundedRectangle(cornerRadius: 2.5).strokeBorder(.primary.opacity(0.6)) } }
            .aspectRatio(1, contentMode: .fit)
            .opacity(day == nil ? 0 : 1)
            .help(day.map { "\(model.date($0).formatted(.dateTime.weekday(.wide).day().month(.wide)))\(isDone ? ": done" : "")" } ?? "")
    }
}
