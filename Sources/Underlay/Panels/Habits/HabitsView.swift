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
                let days = model.days(area.size.width > 760 ? 14 : 7)
                ScrollView {
                    VStack(spacing: 0) {
                        if !model.habits.isEmpty { HabitDays(model: model, days: days) }
                        ForEach(Array(model.habits.enumerated()), id: \.element.id) { index, habit in
                            HabitRow(habit: habit, number: index + 1, days: days, model: model)
                            Divider().opacity(0.5)
                        }
                        add
                        if model.habits.isEmpty {
                            Text("Add a few things you want to do every day, and tick them here.").foregroundStyle(.secondary).padding(.top, 24)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: 980)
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
            TextField("New habit", text: $newName)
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

/// How wide the parts of a row are, the same in all of them.
private enum HabitColumns {
    static let day: CGFloat = 26, streak: CGFloat = 92
}

/// The letters of the weekdays above the dots.
private struct HabitDays: View {
    let model: HabitsModel
    let days: [String]

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            ForEach(days, id: \.self) { day in
                Text(model.date(day), format: .dateTime.weekday(.narrow))
                    .fontWeight(day == model.today ? .bold : .regular)
                    .foregroundStyle(day == model.today ? .primary : .secondary)
                    .frame(width: HabitColumns.day)
            }
            Spacer().frame(width: HabitColumns.streak)
        }
        .font(.caption)
        .padding(.vertical, 4)
        .accessibilityHidden(true)
    }
}

private struct HabitRow: View {
    let habit: Habit
    let number: Int
    let days: [String]
    let model: HabitsModel
    @State private var newName: String?
    @FocusState private var isRenaming: Bool

    var body: some View {
        let isDone = model.isDone(habit), streak = model.streak(habit)
        HStack(spacing: 0) {
            Button { model.toggle(habit.id) } label: {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                    .contentTransition(.symbolEffect(.replace))
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .help(number <= 8 ? "Done today (\(number))" : "Done today")
            .accessibilityLabel(habit.name)
            .accessibilityValue(isDone ? "done today" : "not done today")
            .padding(.trailing, 12)
            name
            Spacer(minLength: 12)
            ForEach(days, id: \.self, content: dot)
            HStack(spacing: 4) {
                if streak > 0 {
                    Image(systemName: "flame.fill").foregroundStyle(isDone ? AnyShapeStyle(.orange) : AnyShapeStyle(.tertiary))
                    Text("\(streak)").monospacedDigit().fontWeight(.medium)
                }
            }
            .frame(width: HabitColumns.streak - 24, alignment: .leading)
            .padding(.leading, 24)
            .help("\(streak == 1 ? "1 day" : "\(streak) days") in a row. The longest so far: \(model.longest(habit)).")
            .accessibilityElement()
            .accessibilityLabel("\(streak) days in a row")
        }
        .frame(height: 48)
        .contentShape(.rect)
        .contextMenu {
            Button("Rename") { rename() }
            Button("Move Up") { model.move(habit.id, by: -1) }.disabled(number == 1)
            Button("Move Down") { model.move(habit.id, by: 1) }.disabled(number == model.habits.count)
            Divider()
            Button("Delete", role: .destructive) { model.delete(habit.id) }
        }
        .disabled(!model.canChange)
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

    private func dot(_ day: String) -> some View {
        let isDone = habit.days.contains(day), isToday = day == model.today
        return Button { model.toggle(habit.id, on: day) } label: {
            ZStack {
                if isDone { Circle().fill(.green.opacity(isToday ? 1 : 0.65)) } else { Circle().fill(.primary.opacity(0.1)) }
                if isToday { Circle().strokeBorder(.primary.opacity(0.35)).padding(-3) }
            }
            .frame(width: 12, height: 12)
            .frame(width: HabitColumns.day, height: 40)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(model.date(day).formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityLabel(model.date(day).formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(isDone ? "done" : "not done")
    }
}
