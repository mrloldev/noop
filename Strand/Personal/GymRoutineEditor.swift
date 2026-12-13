import SwiftUI

/// Builds a routine the way a lifting log does: search, tap to add, then set the plan.
struct GymRoutineEditor: View {
    var existing: PersonalDay.GymRoutine?
    var locked: Bool
    var onSave: (PersonalDay.GymRoutine) -> Void
    var onDelete: (() -> Void)?
    var onCancel: () -> Void

    @Environment(\.colorScheme) private var scheme
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @State private var name: String
    @State private var rows: [Draft]
    @State private var searching = false

    init(existing: PersonalDay.GymRoutine?, locked: Bool,
         onSave: @escaping (PersonalDay.GymRoutine) -> Void,
         onDelete: (() -> Void)?,
         onCancel: @escaping () -> Void) {
        self.existing = existing
        self.locked = locked
        self.onSave = onSave
        self.onDelete = onDelete
        self.onCancel = onCancel
        _name = State(initialValue: existing?.name ?? "")
        _rows = State(initialValue: Self.drafts(from: existing))
    }

    private var imperial: Bool { (UnitSystem(rawValue: unitSystemRaw) ?? .metric) == .imperial }
    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !rows.isEmpty && rows.allSatisfy(\.weightIsValid)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TextField("Routine name", text: $name)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(NoopInk.foreground)
                        .disabled(locked)
                        .accessibilityLabel("Routine name")
                    ForEach($rows) { $row in
                        planRow($row)
                    }
                    if !locked {
                        NoopOutlineButton(title: "Add exercise") { searching = true }
                    }
                    if let onDelete, !locked {
                        Button("Delete routine", role: .destructive, action: onDelete)
                            .buttonStyle(.plain)
                            .font(.system(size: 15))
                            .foregroundStyle(NoopInk.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(20)
            }
            .background(NoopInk.canvas(scheme).ignoresSafeArea())
            .navigationTitle(locked ? name : (existing == nil ? "New routine" : "Routine"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                NoopPrimaryButton(title: "Save") { save() }
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.4)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(NoopInk.canvas(scheme))
            }
            .sheet(isPresented: $searching) {
                ExerciseSearchSheet(taken: Set(rows.map { $0.name.lowercased() })) { hit in
                    rows.append(Draft(name: hit.name, gifURL: hit.gifURL))
                }
            }
        }
    }

    private func planRow(_ row: Binding<Draft>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ExerciseThumb(name: row.wrappedValue.name, url: row.wrappedValue.gifURL, side: 56)
                Text(row.wrappedValue.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NoopInk.foreground)
                Spacer(minLength: 8)
                if !locked {
                    Button {
                        rows.removeAll { $0.id == row.wrappedValue.id }
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(NoopInk.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(row.wrappedValue.name)")
                }
            }
            countField("Sets", value: row.sets, range: 1...30)
            countField("Reps", value: row.reps, range: 1...100)
            HStack {
                Text("Weight")
                    .font(.system(size: 15))
                    .foregroundStyle(NoopInk.secondary)
                    .frame(width: 64, alignment: .leading)
                TextField("–", text: row.weight)
                    .textFieldStyle(.plain)
                    .modifier(GymNumberKeyboard(decimal: true))
                    .multilineTextAlignment(.center)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NoopInk.foreground)
                    .frame(height: 44)
                    .overlay(hairlineField)
                Text(imperial ? "lb" : "kg")
                    .font(.system(size: 15))
                    .foregroundStyle(NoopInk.secondary)
                    .frame(width: 28)
            }
        }
    }

    private var hairlineField: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(NoopInk.border(scheme), lineWidth: NoopLine.hairline)
    }

    private func countField(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 15))
                .foregroundStyle(NoopInk.secondary)
                .frame(width: 64, alignment: .leading)
            TextField("", text: Binding(
                get: { "\(value.wrappedValue)" },
                set: { text in
                    let digits = text.filter(\.isNumber)
                    if digits.isEmpty { return }
                    if let number = Int(digits) {
                        value.wrappedValue = min(range.upperBound, max(range.lowerBound, number))
                    }
                }
            ))
            .textFieldStyle(.plain)
            .modifier(GymNumberKeyboard(decimal: false))
            .multilineTextAlignment(.center)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(NoopInk.foreground)
            .frame(height: 44)
            .overlay(hairlineField)
        }
    }

    private func save() {
        let title = name.trimmingCharacters(in: .whitespaces)
        guard canSave else { return }
        let system: UnitSystem = imperial ? .imperial : .metric
        let exercises = rows.map(\.name)
        let sets = rows.map(\.sets)
        let reps = rows.map(\.reps)
        let targets: [Double?] = rows.map { row in
            let text = row.weight.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, let value = LiftFormat.number(text), value > 0 else { return nil }
            let kilograms = LiftFormat.kilograms(fromDisplay: value, system: system)
            guard kilograms <= 500 else { return nil }
            return kilograms
        }
        if locked, let existing {
            var next = existing
            next.sets = sets
            next.reps = reps
            next.targets = targets
            onSave(next)
            return
        }
        let id = existing?.id ?? UUID().uuidString
        onSave(PersonalDay.GymRoutine(id: id, name: title, exercises: exercises,
                                      sets: sets, reps: reps, targets: targets, day: existing?.day))
    }

    private static func drafts(from routine: PersonalDay.GymRoutine?) -> [Draft] {
        guard let routine else { return [] }
        let imperial = (UnitSystem(rawValue: UserDefaults.standard.string(forKey: UnitPrefs.systemKey) ?? "") ?? .metric) == .imperial
        let system: UnitSystem = imperial ? .imperial : .metric
        return routine.exercises.enumerated().map { index, exercise in
            let text: String
            if let kilograms = routine.targetWeight(at: index) {
                text = LiftFormat.trim(LiftFormat.display(fromKilograms: kilograms, system: system))
            } else {
                text = ""
            }
            return Draft(name: exercise, sets: routine.plannedSets(at: index),
                         reps: routine.plannedReps(at: index), weight: text)
        }
    }
}

private struct Draft: Identifiable {
    var id = UUID()
    var name: String
    var sets: Int = PersonalDay.defaultSetCount
    var reps: Int = PersonalDay.defaultReps
    var weight: String = ""
    var gifURL: URL?

    var weightIsValid: Bool {
        let text = weight.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return true }
        guard let value = LiftFormat.number(text), value > 0, value < 2_000 else { return false }
        return true
    }
}

private struct ExerciseSearchSheet: View {
    var taken: Set<String>
    var onAdd: (ExerciseMedia.Hit) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""
    @State private var hits: [ExerciseMedia.Hit] = []
    @State private var added: Set<String> = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextField("Search exercises", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17))
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(NoopInk.border(scheme), lineWidth: 1)
                    )
                    .padding(20)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if hits.isEmpty {
                            Text(query.trimmingCharacters(in: .whitespaces).count < 2
                                 ? "Type an exercise"
                                 : "No matches")
                                .font(.system(size: 15))
                                .foregroundStyle(NoopInk.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 20)
                        }
                        ForEach(hits) { hit in
                            Button {
                                guard !taken.contains(hit.name.lowercased()),
                                      !added.contains(hit.id) else { return }
                                added.insert(hit.id)
                                onAdd(hit)
                            } label: {
                                HStack(spacing: 12) {
                                    ExerciseThumb(name: hit.name, url: hit.gifURL)
                                        .allowsHitTesting(false)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(hit.name)
                                            .font(.system(size: 17))
                                            .foregroundStyle(NoopInk.foreground)
                                            .multilineTextAlignment(.leading)
                                        if !hit.muscle.isEmpty {
                                            Text(hit.muscle)
                                                .font(.system(size: 13))
                                                .foregroundStyle(NoopInk.secondary)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                    Image(systemName: added.contains(hit.id) || taken.contains(hit.name.lowercased())
                                          ? "checkmark" : "plus")
                                        .foregroundStyle(NoopInk.foreground)
                                }
                                .padding(.horizontal, 20)
                                .frame(minHeight: 72)
                            }
                            .buttonStyle(.plain)
                            NoopHairline().padding(.leading, 80)
                        }
                    }
                }
            }
            .background(NoopInk.canvas(scheme).ignoresSafeArea())
            .navigationTitle("Add exercise")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .safeAreaInset(edge: .bottom, spacing: 0) {
                NoopPrimaryButton(title: "Done") { dismiss() }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(NoopInk.canvas(scheme))
            }
            .task(id: query) {
                let current = query
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, current == query else { return }
                hits = await ExerciseMedia.search(current)
            }
        }
    }
}
