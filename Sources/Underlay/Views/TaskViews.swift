import AppKit
import SwiftUI
import UnderlayCore

/// A task in the all-day row: a circle, then the title.
struct TaskChipView: View {
    /// The part at the left edge where a click completes the task.
    static let circleWidth: CGFloat = 18
    static let color = Color(hex: "#4285f4")

    let task: GoogleTask

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle").font(.caption2)
            Text(task.displayTitle).font(.caption.weight(.medium)).lineLimit(1).strikethrough(task.isCompleted)
        }
        .padding(.horizontal, 4)
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(Self.color.opacity(0.85), in: .rect(cornerRadius: 4))
        .clipShape(.rect(cornerRadius: 4))
        .opacity(task.isCompleted ? 0.5 : 1)
        .contentShape(.rect)
        .help(task.displayTitle)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Task: \(task.displayTitle)\(task.isCompleted ? ", completed" : "")")
    }
}

/// Today's "3 pending tasks".
struct PendingChipView: View {
    let count: Int

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.circle").font(.caption2)
            Text("^[\(count) pending task](inflect: true)").font(.caption.weight(.medium)).lineLimit(1)
        }
        .padding(.horizontal, 4)
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(.primary)
        .background(RoundedRectangle(cornerRadius: 4).strokeBorder(TaskChipView.color, lineWidth: 1.5))
        .contentShape(.rect)
    }
}

/// The button that completes or reopens a task.
struct TaskCircle: View {
    let task: GoogleTask
    let store: TaskStore

    var body: some View {
        Button { Task { await store.setCompleted(task, !task.isCompleted) } } label: {
            Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(TaskChipView.color)
        }
        .buttonStyle(.borderless)
        .disabled(!store.canEdit(task))
        .help(task.isCompleted ? "Mark as not completed" : "Mark as completed")
        .accessibilityLabel(task.isCompleted ? "Mark as not completed" : "Mark as completed")
    }
}

struct TaskDetailView: View {
    let task: GoogleTask
    let store: TaskStore
    let geometry: WeekGeometry
    let onEdit: (GoogleTask) -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TaskCircle(task: task, store: store)
                Text(task.displayTitle).strikethrough(task.isCompleted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.title3.weight(.semibold))
            if let day = task.day(in: geometry.calendar) {
                Text(day.formatted(geometry.dateStyle.weekday(.abbreviated).month(.abbreviated).day())).foregroundStyle(.secondary)
            }
            if let list = store.list(for: task) {
                Label(list.title ?? "Tasks", systemImage: "checklist")
            }
            if let notes = task.notes, !notes.isEmpty {
                let text = Text(linkified(notes)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                ViewThatFits(in: .vertical) {
                    text
                    ScrollView { text }
                }
                .frame(maxHeight: 160)
            }
            if task.isAssigned {
                Text("Assigned to you in Google Docs or Chat.").font(.callout).foregroundStyle(.secondary)
            }
            if let link = task.assignmentInfo?.linkToTask ?? task.webViewLink, link.scheme == "https" {
                Button("Open in Google") { NSWorkspace.shared.open(link) }.buttonStyle(.link)
            }
            Divider()
            HStack {
                Button("Edit") {
                    close()
                    onEdit(task)
                }
                Spacer()
                Button("Delete", role: .destructive, action: delete)
            }
            .disabled(!store.canEdit(task))
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
    }

    private func delete() {
        close()
        if task.isAssigned, !Prompts.deleteAssignedTask() { return }
        Task { await store.delete(task) }
    }
}

/// What is behind today's "pending tasks" entry.
struct PendingTasksView: View {
    let store: TaskStore
    let geometry: WeekGeometry
    let onEdit: (GoogleTask) -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pending tasks").font(.title3.weight(.semibold))
            let rows = VStack(alignment: .leading, spacing: 8) {
                ForEach(store.pendingTasks) { row($0) }
            }
            ViewThatFits(in: .vertical) {
                rows
                ScrollView { rows }
            }
            .frame(maxHeight: 300)
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
    }

    private func row(_ task: GoogleTask) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            TaskCircle(task: task, store: store)
            Button {
                close()
                onEdit(task)
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(task.displayTitle)
                    if let day = task.day(in: geometry.calendar) {
                        Text(day.formatted(geometry.dateStyle.month(.abbreviated).day().year()))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Edit")
        }
    }
}
