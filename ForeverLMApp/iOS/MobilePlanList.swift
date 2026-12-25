import SwiftUI

// MARK: - The Plan on the iPhone and iPad
//
// The Mac's Space › Plan (`SpacePlanPage`, docs-site/plan.md): a year's quarters, each opening its plan
// Page (`PlanQuarter`), made from the Mac's template the first time. The week and the day are the Mac's
// Calendar, which the Mac's `/plan` chat fills; the phone has no planning chat.

/// The Plan place: a stepper through years, and the year's quarters as rows.
struct MobilePlanList: View {
    /// The split view's open page; nil on a phone, where a row pushes the page.
    var selection: Binding<String?>? = nil

    @Environment(MobileSpaceStore.self) private var store
    @Environment(\.spaceNavigation) private var navigation
    @State private var actions = MobileSpaceActions()
    /// The year whose quarters are listed; nil for this year.
    @State private var shownYear: Int?
    @State private var editingGoal: GoalEditor?
    @State private var openQuarter: PlanQuarter?

    private var thisQuarter: PlanQuarter { PlanQuarter.containing(Date()) }
    private var year: Int { shownYear ?? thisQuarter.year }

    var body: some View {
        List {
            Section { stepper }
            ForEach(1...4, id: \.self) { number in
                let quarter = PlanQuarter(year: year, quarter: number)
                Section {
                    row(quarter)
                    if openQuarter == quarter {
                        MobileQuarterDetails(quarter: quarter) { goal in
                            editingGoal = GoalEditor(draft: goal, original: goal)
                        } add: { deadline in
                            editingGoal = GoalEditor(draft: MobileSpaceGoal(
                                id: UUID().uuidString.lowercased(), title: "", deadline: deadline, isDone: false))
                        }
                    }
                }
            }
        }
        .navigationTitle(MobileSpacePlace.plan.title)
        .refreshable { await store.refresh() }
        .sheet(item: $editingGoal) { entry in
            MobilePlanGoalSheet(draft: entry.draft, isNew: entry.original == nil) { draft in
                let original = entry.original
                try await store.writeSpaceItems { try $0.savePlanGoal(draft, original: original) }
            }
        }
        .spaceActions(actions)
        .accessibilityIdentifier("space.list.plan")
    }

    private func row(_ quarter: PlanQuarter) -> some View {
        let page = store.pages.first { $0.id == quarter.id }
        let isNow = quarter == thisQuarter
        return HStack(spacing: 12) {
            Button {
                actions.openPlan(quarter, store: store, navigation: navigation)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(quarter.title)
                        .font(.body.weight(isNow ? .semibold : .regular))
                    Text(quarter.rangeText()).font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            .accessibilityIdentifier("space.plan.\(quarter.key)")
            if isNow {
                Text("Now").font(.caption.weight(.medium)).foregroundStyle(Color.accentColor)
            }
            if let page {
                Text(MobileSpaceDateText.short(page.editedAt)).font(.footnote).foregroundStyle(.secondary)
            }
            Button {
                openQuarter = openQuarter == quarter ? nil : quarter
            } label: {
                Image(systemName: openQuarter == quarter ? "chevron.up" : "chevron.down")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(openQuarter == quarter ? "Hide \(quarter.title) details" : "Show \(quarter.title) details")
            .accessibilityIdentifier("space.plan.details.\(quarter.key)")
        }
        .listRowBackground(selection?.wrappedValue == page?.id && page != nil ? Color.accentColor.opacity(0.15) : nil)
    }

    private struct GoalEditor: Identifiable {
        let draft: MobileSpaceGoal
        var original: MobileSpaceGoal?
        var id: String { draft.id }
    }

    /// ‹ 2026 ›, and a way back to this year.
    private var stepper: some View {
        HStack(spacing: 12) {
            Button {
                step(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .minimumTouchTarget(drawnAt: 12)
            }
            .accessibilityLabel("Previous year")
            Text(String(year))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
            Button {
                step(1)
            } label: {
                Image(systemName: "chevron.right")
                    .minimumTouchTarget(drawnAt: 12)
            }
            .accessibilityLabel("Next year")
            Spacer()
            if year != thisQuarter.year {
                Button("This Year") { shownYear = nil }
                    .font(.subheadline)
            }
        }
        .textCase(nil)
        .buttonStyle(.borderless)
    }

    private func step(_ count: Int) {
        let next = year + count
        shownYear = next == thisQuarter.year ? nil : next
    }
}

private struct MobileQuarterDetails: View {
    let quarter: PlanQuarter
    let edit: (MobileSpaceGoal) -> Void
    let add: (Date) -> Void
    @Environment(MobileSpaceStore.self) private var store
    @State private var markdown = ""
    @State private var loadedRevision: String?
    @State private var saving = false
    @State private var failure: String?

    private var revision: String? { store.pages.first { $0.id == quarter.id }?.bodyRevision }

    private var firstDeadline: Date? {
        let calendar = PlanQuarter.gregorian()
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())),
              let start = quarter.start(), let end = quarter.end(), tomorrow < end else { return nil }
        return max(tomorrow, start)
    }

    var body: some View {
        let objectives = PlanOutline.items(under: "Objectives", in: markdown)
        let calendar = PlanQuarterWeeks.weekCalendar()
        if let failure {
            Text(failure).foregroundStyle(.secondary)
        }
        if !objectives.isEmpty {
            DisclosureGroup("Objectives") {
                ForEach(Array(objectives.enumerated()), id: \.offset) { _, objective in
                    MobileSpaceInlineText(markdown: objective)
                }
            }
        }
        DisclosureGroup("Goals") {
            ForEach(store.goals.filter { quarter.contains($0.deadline) }) { goal in
                Button {
                    edit(goal)
                } label: {
                    HStack {
                        Image(systemName: goal.isDone ? "checkmark.circle.fill" : "circle")
                        MobileSpaceInlineText(markdown: goal.title)
                        Text(goal.deadline, format: .dateTime.month(.abbreviated).day()).font(.footnote).foregroundStyle(.secondary)
                    }
                    .modifier(FullRowTap())
                }
                .buttonStyle(.borderless)
                .tint(.primary)
            }
            if let firstDeadline {
                Button {
                    add(firstDeadline)
                } label: {
                    Label("New Goal", systemImage: "plus").modifier(FullRowTap())
                }
                .buttonStyle(.borderless)
            }
        }
        DisclosureGroup("Weeks") {
            ForEach(PlanQuarterWeeks.weekStarts(of: quarter, calendar: calendar), id: \.self) { monday in
                DisclosureGroup(PlanWeekDeliverables.heading(for: monday, calendar: calendar)) {
                    let deliverables = PlanWeekDeliverables.deliverables(for: monday, in: markdown, quarter: quarter,
                                                                        objectiveNames: objectives, calendar: calendar)
                    ForEach(Array(deliverables.enumerated()), id: \.offset) { _, deliverable in
                        Button {
                            toggle(deliverable, monday: monday, calendar: calendar)
                        } label: {
                            HStack {
                                Image(systemName: deliverable.isDone ? "checkmark.circle.fill" : "circle")
                                MobileSpaceInlineText(markdown: deliverable.text)
                                if let due = deliverable.due { Text(due).font(.footnote).foregroundStyle(.secondary) }
                            }
                            .modifier(FullRowTap())
                        }
                        .tint(.primary)
                        .buttonStyle(.borderless)
                        .accessibilityValue(deliverable.isDone ? "Done" : "Open")
                        .disabled(saving || loadedRevision != revision)
                    }
                    if deliverables.isEmpty { Text("No deliverables").foregroundStyle(.secondary) }
                }
            }
        }
        .task(id: revision) {
            guard revision != nil else {
                markdown = ""
                loadedRevision = nil
                failure = nil
                return
            }
            do {
                let body = try await store.body(of: quarter.id)
                if !Task.isCancelled {
                    markdown = body.markdown
                    loadedRevision = body.revision
                    failure = nil
                }
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }

    private func toggle(_ deliverable: PlanDeliverable, monday: Date, calendar: Calendar) {
        guard !saving, let revision = loadedRevision,
              let next = PlanWeekDeliverables.setting(deliverable, done: !deliverable.isDone, weekOf: monday,
                                                       in: markdown, quarter: quarter, calendar: calendar) else { return }
        Task {
            saving = true
            defer { saving = false }
            do {
                let saved = try await store.saveBody(next, of: quarter.id, expectedRevision: revision)
                loadedRevision = saved
                markdown = next
                failure = nil
            } catch {
                failure = error.localizedDescription
            }
        }
    }

}

/// A borderless button takes touches on its words alone; this gives it the row.
private struct FullRowTap: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }
}

private struct MobilePlanGoalSheet: View {
    @State var draft: MobileSpaceGoal
    let isNew: Bool
    let save: (MobileSpaceGoal) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var failure: String?
    @State private var opened: MobileSpaceGoal?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $draft.title)
                    .submitLabel(.done)
                DatePicker("Deadline", selection: $draft.deadline, displayedComponents: .date)
                if !isNew { Toggle("Done", isOn: $draft.isDone) }
                if let failure { Text(failure).foregroundStyle(.errorText) }
            }
            .navigationTitle(isNew ? "New Goal" : "Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            saving = true
                            defer { saving = false }
                            do {
                                try await save(draft)
                                dismiss()
                            } catch {
                                failure = error.localizedDescription
                            }
                        }
                    }
                    .disabled(MobileSpaceListing.cleanedTitle(draft.title) == nil)
                }
            }
            .disabled(saving)
        }
        // A swipe never throws away what was typed; Cancel does.
        .interactiveDismissDisabled(saving || (opened.map { $0 != draft } ?? false))
        .onAppear { if opened == nil { opened = draft } }
    }
}
