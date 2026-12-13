import SwiftUI
import StrandDesign

// Sports the wearer actually does, with windsurfing as a first-class switch, and the gym
// routines they want to run. Starting a sport goes through the same live workout as Start.

struct MyTrainingSection: View {
    @AppStorage(PersonalDay.mySportsKey) private var sportsRaw = ""
    @AppStorage(FitnessBridge.tickKey) private var fitnessTick = 0
    @State private var routines: [PersonalDay.GymRoutine] = []
    @State private var editingRoutine = false

    private var sports: [String] { PersonalDay.decodeSports(sportsRaw) }
    private var windsurfs: Bool {
        sports.contains { $0.caseInsensitiveCompare(PersonalDay.windsurfing) == .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space3) {
            NoopCard(padding: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Sports you do")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Toggle("Windsurfing", isOn: windsurfBinding)
                        .font(StrandFont.body)
                        .tint(StrandPalette.textPrimary)
                        .accessibilityLabel("I windsurf")
                    if !sports.isEmpty {
                        MySportsStartRow(sports: sports)
                    }
                    Menu {
                        ForEach(addableSports, id: \.self) { name in
                            Button(name) { setSports(PersonalDay.togglingSport(name, in: sports)) }
                        }
                    } label: {
                        Label("Add a sport", systemImage: "plus")
                            .font(StrandFont.footnote.weight(.semibold))
                            .foregroundStyle(StrandPalette.textPrimary)
                    }
                    .accessibilityLabel("Add a sport you do")
                }
            }

            NoopCard(padding: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Gym routines")
                            .font(StrandFont.subhead)
                            .foregroundStyle(StrandPalette.textPrimary)
                        Spacer()
                        Button("Add") { editingRoutine = true }
                            .buttonStyle(.plain)
                            .font(StrandFont.footnote.weight(.semibold))
                            .foregroundStyle(StrandPalette.textPrimary)
                            .accessibilityLabel("Add a gym routine")
                    }
                    if routines.isEmpty {
                        Text("Exercises you can check off on a gym day.")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ForEach(routines) { routine in
                            GymRoutineBlock(routine: routine) {
                                routines.removeAll { $0.id == routine.id }
                                saveRoutines()
                            }
                        }
                    }
                }
            }
        }
        .onAppear(perform: reloadRoutines)
        .onChangeCompat(of: fitnessTick) { _ in reloadRoutines() }
        .sheet(isPresented: $editingRoutine) {
            GymRoutineEditor(existing: nil, locked: false, onSave: { routine in
                routines.append(routine)
                saveRoutines()
                editingRoutine = false
            }, onDelete: nil, onCancel: {
                editingRoutine = false
            })
        }
    }

    private var windsurfBinding: Binding<Bool> {
        Binding(
            get: { windsurfs },
            set: { on in
                let has = windsurfs
                if on != has { setSports(PersonalDay.togglingSport(PersonalDay.windsurfing, in: sports)) }
            }
        )
    }

    private var addableSports: [String] {
        let have = Set(sports.map { $0.lowercased() })
        let preferred = PersonalDay.suggestedSports.filter { !have.contains($0.lowercased()) }
        let rest = WorkoutCatalog.all.map(\.name).filter { !have.contains($0.lowercased()) && !preferred.contains($0) }
        return preferred + rest
    }

    private func setSports(_ names: [String]) {
        sportsRaw = names.joined(separator: ",")
    }

    private func reloadRoutines() {
        routines = PersonalDay.ensuredRoutines()
    }

    private func saveRoutines() {
        routines = PersonalDay.pinningStarters(routines)
        UserDefaults.standard.set(PersonalDay.encodeRoutines(routines), forKey: PersonalDay.gymRoutinesKey)
    }
}

private struct MySportsStartRow: View {
    let sports: [String]
    @EnvironmentObject private var model: AppModel
    @State private var showLive = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sports, id: \.self) { name in
                    Button {
                        if model.activeWorkout == nil { model.startWorkout(sport: name) }
                        showLive = true
                    } label: {
                        Label(name, systemImage: WorkoutTypeIconography.systemSymbolName(for: name))
                            .font(StrandFont.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(StrandPalette.surfaceInset, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .accessibilityLabel("Start \(name)")
                }
            }
        }
        .sheet(isPresented: $showLive) {
            LiveWorkoutView(onClose: { showLive = false })
                .environmentObject(model.live)
        }
    }
}

private struct GymRoutineBlock: View {
    let routine: PersonalDay.GymRoutine
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(routine.name)
                .font(StrandFont.body.weight(.semibold))
                .foregroundStyle(StrandPalette.textPrimary)
            Text(routine.exercises.indices.map { routine.planLine(at: $0) }.joined(separator: "\n"))
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if !PersonalDay.starterIDs.contains(routine.id) {
                Button("Remove", action: onDelete)
                    .buttonStyle(.plain)
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .accessibilityLabel("Remove \(routine.name)")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(StrandPalette.textPrimary.opacity(0.35), lineWidth: 1)
        )
    }
}

/// Today's gym. A folder of routines, then one exercise whose sets stay on screen while each
/// row takes its own weight, reps, and check.
struct GymTodaySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var model: AppModel
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(FitnessBridge.tickKey) private var fitnessTick = 0
    @State private var routines: [PersonalDay.GymRoutine] = []
    @State private var pick: PersonalDay.GymPick?
    @State private var logs: [PersonalDay.GymSetLog] = []
    @State private var fields: [String: String] = [:]
    @State private var extraRows: [String: Int] = [:]
    @FocusState private var focusedField: GymField?

    private enum GymField: Hashable {
        case weight(String, Int)
        case reps(String, Int)
    }

    private var today: String { PersonalDay.todayKey() }
    private var imperial: Bool { (UnitSystem(rawValue: unitSystemRaw) ?? .metric) == .imperial }
    private var choices: [PersonalDay.GymRoutine] {
        PersonalDay.choosableRoutines(on: today, in: routines)
    }
    private var routine: PersonalDay.GymRoutine? {
        guard let pick, pick.day == today else { return nil }
        return routines.first { $0.id == pick.routineId }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let routine, let pick, pick.day == today, pick.tracking || pick.finished {
                        if pick.finished {
                            finished(routine)
                        } else {
                            tracking(routine, pick: pick)
                        }
                    } else {
                        chooser
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .background(StrandPalette.surfaceBase.ignoresSafeArea())
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .navigationTitle("Gym")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .onAppear(perform: reload)
        .onChangeCompat(of: fitnessTick) { _ in reload() }
    }

    private var chooser: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Routines")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
            if choices.isEmpty {
                Text("No routines yet.")
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textSecondary)
            } else {
                ForEach(choices) { routine in
                    VStack(alignment: .leading, spacing: 16) {
                        Text(routine.name)
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(routine.exercises.enumerated()), id: \.offset) { _, exercise in
                                Text(exercise)
                                    .font(StrandFont.body)
                                    .foregroundStyle(StrandPalette.textSecondary)
                            }
                        }
                        inkButton("Start") { start(routine) }
                            .accessibilityLabel("Start \(routine.name)")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(StrandPalette.textPrimary.opacity(0.35), lineWidth: 1)
                    )
                }
            }
        }
    }

    private func tracking(_ routine: PersonalDay.GymRoutine, pick: PersonalDay.GymPick) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            HStack(alignment: .firstTextBaseline) {
                Text(routine.name)
                    .font(StrandFont.title2)
                    .foregroundStyle(StrandPalette.textPrimary)
                Spacer(minLength: 8)
                Button("Finish") { finish(pick) }
                    .buttonStyle(.plain)
                    .font(StrandFont.headline.weight(.semibold))
                    .foregroundStyle(StrandPalette.surfaceBase)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(StrandPalette.textPrimary, in: Capsule())
                    .accessibilityLabel("Finish the gym session")
            }
            ForEach(Array(routine.exercises.enumerated()), id: \.offset) { offset, exercise in
                let todaySets = PersonalDay.sessionSets(exercise: exercise, day: today, in: logs)
                let rows = rowCount(planned: routine.plannedSets(at: offset), logged: todaySets, exercise: exercise)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        ExerciseThumb(name: exercise, side: 44)
                        Text(exercise)
                            .font(StrandFont.headline)
                            .foregroundStyle(NoopInk.foreground)
                    }
                    setTable(exercise: exercise, rows: rows, logged: todaySets,
                             plannedReps: routine.plannedReps(at: offset),
                             plannedKg: routine.targetWeight(at: offset))
                    Button { addSet(exercise: exercise, rows: rows) } label: {
                        Text("Add set")
                            .font(StrandFont.body)
                            .foregroundStyle(StrandPalette.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(StrandPalette.textPrimary.opacity(0.35), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add a set to \(exercise)")
                }
            }
            Button("Change routine") {
                focusedField = nil
                savePick(nil)
            }
            .buttonStyle(.plain)
            .font(StrandFont.footnote)
            .foregroundStyle(StrandPalette.textSecondary)
        }
    }

    private func finished(_ routine: PersonalDay.GymRoutine) -> some View {
        let names = routine.exercises.filter { exercise in
            logs.contains { $0.exercise.caseInsensitiveCompare(exercise) == .orderedSame }
        }
        return VStack(alignment: .leading, spacing: 20) {
            Text(routine.name)
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
            if names.isEmpty {
                Text("No sets logged.")
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textSecondary)
            } else {
                ForEach(names, id: \.self) { exercise in
                    progressBlock(title: exercise, days: PersonalDay.history(exercise: exercise, in: logs))
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(StrandPalette.textPrimary.opacity(0.35), lineWidth: 1)
                        )
                }
            }
            Button("Log more") {
                guard var next = pick else { return }
                next.tracking = true
                next.finished = false
                savePick(next)
            }
            .buttonStyle(.plain)
            .font(StrandFont.footnote)
            .foregroundStyle(StrandPalette.textSecondary)
        }
    }

    private func setTable(exercise: String, rows: Int, logged: [PersonalDay.GymSetLog],
                          plannedReps: Int, plannedKg: Double?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Set")
                    .frame(width: 28, alignment: .leading)
                Text("Previous")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(imperial ? "lb" : "kg")
                    .frame(width: 76)
                Text("Reps")
                    .frame(width: 64)
                Image(systemName: "checkmark")
                    .frame(width: 36)
            }
            .font(StrandFont.footnote)
            .foregroundStyle(NoopInk.secondary)
            .padding(.bottom, 8)
            ForEach(0..<rows, id: \.self) { row in
                setRow(exercise: exercise, index: row, logged: logged,
                       plannedReps: plannedReps, plannedKg: plannedKg)
            }
        }
    }

    private func setRow(exercise: String, index: Int, logged: [PersonalDay.GymSetLog],
                        plannedReps: Int, plannedKg: Double?) -> some View {
        let entry = logged.first { $0.index == index }
        let previous = PersonalDay.previousSet(exercise: exercise, index: index, today: today, in: logs)
        return HStack(spacing: 8) {
            Text("\(index + 1)")
                .font(StrandFont.body.weight(.semibold))
                .foregroundStyle(NoopInk.foreground)
                .frame(width: 28, alignment: .leading)
            Text(previousLabel(previous))
                .font(StrandFont.footnote)
                .foregroundStyle(NoopInk.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            numberField(
                text: weightBinding(exercise: exercise, index: index, entry: entry, planned: plannedKg),
                prompt: "–",
                field: .weight(exercise.lowercased(), index),
                width: 76,
                decimal: true
            )
            numberField(
                text: repsBinding(exercise: exercise, index: index, entry: entry, planned: plannedReps),
                prompt: "–",
                field: .reps(exercise.lowercased(), index),
                width: 64,
                decimal: false
            )
            checkButton(logged: entry != nil) {
                toggleSet(exercise: exercise, index: index, entry: entry,
                          plannedReps: plannedReps, plannedKg: plannedKg)
            }
            .accessibilityLabel(entry == nil ? "Log set \(index + 1)" : "Uncheck set \(index + 1)")
        }
        .frame(minHeight: 56)
    }

    private func numberField(text: Binding<String>, prompt: String, field: GymField,
                             width: CGFloat, decimal: Bool) -> some View {
        TextField("", text: text, prompt: Text(prompt).foregroundStyle(NoopInk.tertiary))
            .textFieldStyle(.plain)
            .modifier(GymNumberKeyboard(decimal: decimal))
            .multilineTextAlignment(.center)
            .font(StrandFont.number(20))
            .foregroundStyle(NoopInk.foreground)
            .focused($focusedField, equals: field)
            .frame(width: width, height: 44)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(focusedField == field ? NoopInk.foreground : NoopInk.border(scheme),
                            lineWidth: focusedField == field ? 1 : NoopLine.hairline)
            )
    }

    private func checkButton(logged: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "checkmark")
                .font(StrandFont.headline.weight(.semibold))
                .foregroundStyle(logged ? StrandPalette.surfaceBase : Color.clear)
                .frame(width: 36, height: 36)
                .background {
                    if logged {
                        Circle().fill(StrandPalette.textPrimary)
                    } else {
                        Circle().stroke(StrandPalette.textPrimary, lineWidth: 1.5)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private func progressBlock(title: String, days: [PersonalDay.GymDaySets]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
            ForEach(days, id: \.day) { day in
                VStack(alignment: .leading, spacing: 2) {
                    Text(dayLabel(day.day))
                        .font(StrandFont.footnote.weight(.semibold))
                        .foregroundStyle(StrandPalette.textPrimary)
                    ForEach(day.sets) { set in
                        Text("\(mass(set.kilograms)) × \(set.reps)")
                            .font(StrandFont.body)
                            .foregroundStyle(StrandPalette.textPrimary)
                    }
                }
            }
        }
    }

    private func progressCaption(done: Int, planned: Int?) -> String {
        guard let planned, planned > 0 else { return "\(done) logged" }
        return "\(done) of \(planned)"
    }

    private func inkButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(StrandFont.headline.weight(.semibold))
                .foregroundStyle(StrandPalette.surfaceBase)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(StrandPalette.textPrimary,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var unitSystem: UnitSystem { imperial ? .imperial : .metric }

    private func mass(_ kilograms: Double) -> String {
        UnitFormatter.massFromKilograms(kilograms, system: imperial ? .imperial : .metric)
    }

    private func dayLabel(_ day: String) -> String {
        if day == today { return "Today" }
        let parser = DateFormatter()
        parser.calendar = Calendar(identifier: .gregorian)
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = .current
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: day) else { return day }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    private func start(_ routine: PersonalDay.GymRoutine) {
        if model.activeWorkout == nil { model.startWorkout(sport: "Strength") }
        let exercise = routine.exercises.first ?? ""
        savePick(PersonalDay.beginTracking(PersonalDay.choosing(routine, day: today), exercise: exercise))
    }

    private func rowCount(planned: Int?, logged: [PersonalDay.GymSetLog], exercise: String) -> Int {
        let fromLogs = (logged.compactMap(\.index).max() ?? -1) + 1
        let base = max(planned ?? 0, fromLogs, 1)
        return max(base, extraRows[exercise.lowercased()] ?? 0)
    }

    private func addSet(exercise: String, rows: Int) {
        extraRows[exercise.lowercased()] = rows + 1
    }

    private func fieldKey(_ exercise: String, _ index: Int, _ part: String) -> String {
        "\(exercise.lowercased())#\(index)#\(part)"
    }

    private func displayWeight(_ kilograms: Double) -> String {
        LiftFormat.trim(LiftFormat.display(fromKilograms: kilograms, system: unitSystem))
    }

    private func previousLabel(_ set: PersonalDay.GymSetLog?) -> String {
        guard let set else { return "—" }
        return "\(displayWeight(set.kilograms))×\(set.reps)"
    }

    private func storedWeight(_ text: String) -> Double? {
        guard let value = LiftFormat.number(text), value >= 0 else { return nil }
        let kilograms = LiftFormat.kilograms(fromDisplay: value, system: unitSystem)
        guard kilograms <= 500 else { return nil }
        return kilograms
    }

    private func storedReps(_ text: String) -> Int? {
        guard let value = LiftFormat.number(text) else { return nil }
        let reps = Int(value.rounded())
        guard (1...100).contains(reps), abs(value - Double(reps)) < 0.001 else { return nil }
        return reps
    }

    private func weightBinding(exercise: String, index: Int, entry: PersonalDay.GymSetLog?,
                               planned: Double?) -> Binding<String> {
        let key = fieldKey(exercise, index, "w")
        return Binding(
            get: {
                if let typed = fields[key] { return typed }
                if let entry { return displayWeight(entry.kilograms) }
                if let planned { return displayWeight(planned) }
                return ""
            },
            set: { text in
                fields[key] = text
                guard let entry, let kilograms = storedWeight(text) else { return }
                let reps = storedReps(fields[fieldKey(exercise, index, "r")] ?? "") ?? entry.reps
                logs = PersonalDay.replacingSet(id: entry.id, reps: reps, kilograms: kilograms, in: logs)
                saveLogs()
            }
        )
    }

    private func repsBinding(exercise: String, index: Int, entry: PersonalDay.GymSetLog?,
                             planned: Int) -> Binding<String> {
        let key = fieldKey(exercise, index, "r")
        return Binding(
            get: {
                if let typed = fields[key] { return typed }
                if let entry { return "\(entry.reps)" }
                return "\(planned)"
            },
            set: { text in
                fields[key] = text
                guard let entry, let reps = storedReps(text) else { return }
                let kilograms = storedWeight(fields[fieldKey(exercise, index, "w")] ?? "") ?? entry.kilograms
                logs = PersonalDay.replacingSet(id: entry.id, reps: reps, kilograms: kilograms, in: logs)
                saveLogs()
            }
        )
    }

    private func toggleSet(exercise: String, index: Int, entry: PersonalDay.GymSetLog?,
                           plannedReps: Int, plannedKg: Double?) {
        let weightKey = fieldKey(exercise, index, "w")
        let repsKey = fieldKey(exercise, index, "r")
        if let entry {
            fields[weightKey] = displayWeight(entry.kilograms)
            fields[repsKey] = "\(entry.reps)"
            logs = PersonalDay.removingSet(id: entry.id, in: logs)
            saveLogs()
            return
        }
        let weightText = fields[weightKey] ?? plannedKg.map(displayWeight) ?? ""
        let repsText = fields[repsKey] ?? "\(plannedReps)"
        guard let kilograms = storedWeight(weightText), let reps = storedReps(repsText) else { return }
        fields[weightKey] = weightText
        fields[repsKey] = repsText
        logs = PersonalDay.loggingSet(exercise: exercise, reps: reps, kilograms: kilograms,
                                      day: today, index: index, into: logs)
        saveLogs()
        focusedField = nil
    }

    private func finish(_ pick: PersonalDay.GymPick) {
        if model.activeWorkout?.sport == "Strength" { model.endWorkout() }
        savePick(PersonalDay.finishing(pick))
    }

    private func reload() {
        let defaults = UserDefaults.standard
        routines = PersonalDay.ensuredRoutines(defaults)
        logs = PersonalDay.decodeSets(defaults.data(forKey: PersonalDay.gymSetsKey))
        let saved = PersonalDay.decodePick(defaults.data(forKey: PersonalDay.gymPickKey))
        pick = saved?.day == today ? saved : nil
    }

    private func savePick(_ next: PersonalDay.GymPick?) {
        pick = next
        let defaults = UserDefaults.standard
        if let next {
            defaults.set(PersonalDay.encodePick(next), forKey: PersonalDay.gymPickKey)
        } else {
            defaults.removeObject(forKey: PersonalDay.gymPickKey)
        }
    }

    private func saveLogs() {
        UserDefaults.standard.set(PersonalDay.encodeSets(logs), forKey: PersonalDay.gymSetsKey)
    }
}

struct GymNumberKeyboard: ViewModifier {
    var decimal: Bool

    func body(content: Content) -> some View {
        #if os(iOS)
        content.keyboardType(decimal ? .decimalPad : .numberPad)
        #else
        content
        #endif
    }
}
