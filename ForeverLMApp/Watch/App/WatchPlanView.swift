import SwiftUI

/// The plan from the wrist: what this week (or, at the weekend, next week) is
/// to deliver, ticked here and written into the quarter's plan Page on the
/// iPhone; then the quarter's objectives and goals. The week's hours are on the
/// calendar, which the watch's own Calendar shows.
struct WatchPlanView: View {
    @EnvironmentObject private var store: WatchStore

    var body: some View {
        List {
            if let error = store.commandError {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
            if let plan = store.day.plan {
                if plan.exists {
                    ForEach(plan.weeks) { week in
                        Section {
                            if week.deliverables.isEmpty {
                                Text("No deliverables written for this week.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(week.deliverables) { deliverable in
                                row(deliverable, in: week)
                            }
                        } header: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(week.label)
                                Text(week.heading).font(.caption2).foregroundStyle(.secondary).textCase(nil)
                            }
                        }
                    }
                    if !plan.objectives.isEmpty {
                        Section(plan.quarterTitle + " Objectives") {
                            ForEach(Array(plan.objectives.enumerated()), id: \.offset) { _, objective in
                                Text(objective).font(.footnote)
                            }
                        }
                    }
                } else {
                    Text("No plan for \(plan.quarterTitle) yet. Plan the quarter in ForeverLM on your Mac.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if !plan.goals.isEmpty {
                    Section("Goals") {
                        ForEach(plan.goals) { goal in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: goal.isDone ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(goal.isDone ? .green : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(goal.title).font(.footnote)
                                    Text(goal.deadline, format: .dateTime.month(.abbreviated).day())
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            } else {
                Text(store.hasHeardFromPhone
                     ? "Your iPhone can’t read the plan yet. Turn on iCloud sync in ForeverLM on your iPhone."
                     : "Open ForeverLM on your iPhone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(store.day.plan?.quarterTitle ?? "Plan")
    }

    private func row(_ deliverable: WatchDeliverable, in week: WatchPlanWeek) -> some View {
        Button {
            store.send(.setDeliverable(quarterID: week.quarterID, monday: week.monday,
                                       source: deliverable.source, done: !deliverable.isDone))
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: deliverable.isDone ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(deliverable.isDone ? .green : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(deliverable.text)
                        .lineLimit(4)
                        .strikethrough(deliverable.isDone)
                    if let due = deliverable.due {
                        Text(due).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .disabled(store.isSending)
        .accessibilityValue(deliverable.isDone ? "Done" : "Open")
    }
}
