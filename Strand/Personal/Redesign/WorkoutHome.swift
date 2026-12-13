import SwiftUI
import StrandDesign

/// Workout tab: run, fixed routines, and the other sports. History stays the existing log.
struct WorkoutHome: View {
    @EnvironmentObject private var router: NavRouter
    @Environment(\.colorScheme) private var scheme
    @AppStorage("personal.gymLastRoutine") private var lastRoutineId = ""
    @State private var routines: [PersonalDay.GymRoutine] = []
    @State private var showGym = false
    @State private var showMore = false
    @State private var showRun = false
    @State private var editingRoutine = false
    @State private var editingLocked = false
    @State private var editingId = ""

    private var nextRoutine: PersonalDay.GymRoutine? {
        let starters = routines.filter { PersonalDay.starterIDs.contains($0.id) }
        guard !starters.isEmpty else { return routines.first }
        let order = PersonalDay.starterRoutines.map(\.id)
        guard let index = order.firstIndex(of: lastRoutineId) else {
            return starters.first { $0.id == order.first }
        }
        let nextId = order[(index + 1) % order.count]
        return starters.first { $0.id == nextId } ?? starters.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                runCard
                NoopSectionHeader(title: "Routines")
                    .padding(.top, 32)
                routineList
                NoopOutlineButton(title: "Create routine") { createRoutine() }
                    .padding(.top, 12)
                Button("Start empty workout") { beginEmpty() }
                    .buttonStyle(.plain)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NoopInk.foreground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .padding(.top, 12)
                NoopSectionHeader(title: "Other")
                    .padding(.top, 32)
                sportGrid
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(NoopInk.canvas(scheme).ignoresSafeArea())
        .navigationTitle("Workout")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    WorkoutHistoryView()
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .foregroundStyle(NoopInk.foreground)
                }
                .accessibilityLabel("History")
            }
        }
        .sheet(isPresented: $showGym) { GymTodaySheet() }
        .sheet(isPresented: $showMore) { moreSports }
        #if os(iOS)
        .fullScreenCover(isPresented: $showRun) { RunStartView() }
        #else
        .sheet(isPresented: $showRun) { RunStartView() }
        #endif
        .sheet(isPresented: $editingRoutine) {
            GymRoutineEditor(
                existing: routines.first { $0.id == editingId },
                locked: editingLocked,
                onSave: { saved in save(saved) },
                onDelete: editingLocked || editingId.isEmpty ? nil : { deleteRoutine(editingId) },
                onCancel: { editingRoutine = false }
            )
        }
        .onAppear { routines = PersonalDay.ensuredRoutines() }
    }

    private var runCard: some View {
        Button { showRun = true } label: {
            HStack(spacing: 16) {
                Image(systemName: "figure.run")
                    .font(.system(size: 28, weight: .regular))
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(NoopInk.subtle(scheme)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Run")
                        .font(.system(size: 22, weight: .semibold))
                    Text("Outdoor")
                        .font(.system(size: 15))
                        .foregroundStyle(NoopInk.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(NoopInk.tertiary)
            }
            .foregroundStyle(NoopInk.foreground)
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(NoopInk.border(scheme), lineWidth: NoopLine.hairline)
            )
        }
        .buttonStyle(.plain)
    }

    private var routineList: some View {
        NoopGroup {
            ForEach(Array(routines.enumerated()), id: \.element.id) { index, routine in
                if index > 0 { NoopHairline() }
                HStack(spacing: 12) {
                    Button { edit(routine) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(routine.name)
                                .font(.system(size: 17, weight: .semibold))
                            if PersonalDay.starterIDs.contains(routine.id) {
                                Image(systemName: "lock")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(NoopInk.tertiary)
                            }
                        }
                        Text(routine.exercises.joined(separator: ", "))
                            .font(.system(size: 15))
                            .foregroundStyle(NoopInk.secondary)
                            .lineLimit(1)
                        if routine.id == nextRoutine?.id {
                            Text("Next up")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(NoopInk.secondary)
                        }
                    }
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 8)
                    if routine.id == nextRoutine?.id {
                        WorkoutLaunchButton(sport: "Strength", before: { arm(routine) }) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(NoopInk.onForeground(scheme))
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(NoopInk.foreground))
                        }
                        .accessibilityLabel("Start \(routine.name)")
                    } else {
                        WorkoutLaunchButton(sport: "Strength", before: { arm(routine) }) {
                            Image(systemName: "play")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(NoopInk.foreground)
                                .frame(width: 44, height: 44)
                                .background(Circle().stroke(NoopInk.border(scheme), lineWidth: 1))
                        }
                        .accessibilityLabel("Start \(routine.name)")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 72)
            }
        }
    }

    private var sportGrid: some View {
        let items: [(String, String, String)] = [
            ("Windsurfing", "wind", "Windsurfing"),
            ("Cycling", "bicycle", "Cycling"),
            ("Swim", "figure.pool.swim", "Pool swim"),
            ("Walk", "figure.walk", "Walking"),
            ("Hike", "figure.hiking", "Hiking"),
            ("Yoga", "figure.yoga", "Yoga"),
            ("Tennis", "figure.tennis", "Tennis"),
            ("Surf", "figure.surfing", "Surfing"),
        ]
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(items, id: \.2) { item in
                WorkoutLaunchButton(sport: item.2) {
                    VStack(spacing: 8) {
                        Image(systemName: item.1)
                            .font(.system(size: 22))
                        Text(item.0)
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(NoopInk.foreground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 88)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(NoopInk.border(scheme), lineWidth: NoopLine.hairline)
                    )
                }
            }
            Button { showMore = true } label: {
                VStack(spacing: 8) {
                    Image(systemName: "ellipsis")
                    Text("More")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(NoopInk.foreground)
                .frame(maxWidth: .infinity)
                .frame(height: 88)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(NoopInk.border(scheme), lineWidth: NoopLine.hairline)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var moreSports: some View {
        NavigationStack {
            List(WorkoutCatalog.all) { sport in
                WorkoutLaunchButton(sport: sport.name) {
                    Text(sport.name)
                        .font(.system(size: 17))
                        .foregroundStyle(NoopInk.foreground)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .navigationTitle("Sports")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }

    private func arm(_ routine: PersonalDay.GymRoutine) {
        lastRoutineId = routine.id
        let exercise = routine.exercises.first ?? ""
        let pick = PersonalDay.beginTracking(PersonalDay.choosing(routine, day: PersonalDay.todayKey()), exercise: exercise)
        UserDefaults.standard.set(PersonalDay.encodePick(pick), forKey: PersonalDay.gymPickKey)
        showGym = true
    }

    private func edit(_ routine: PersonalDay.GymRoutine) {
        editingLocked = PersonalDay.starterIDs.contains(routine.id)
        editingId = routine.id
        editingRoutine = true
    }

    private func createRoutine() {
        editingLocked = false
        editingId = ""
        editingRoutine = true
    }

    private func save(_ routine: PersonalDay.GymRoutine) {
        var rows = PersonalDay.ensuredRoutines()
        if let index = rows.firstIndex(where: { $0.id == routine.id }) {
            if PersonalDay.starterIDs.contains(routine.id) {
                rows[index].sets = routine.sets
                rows[index].reps = routine.reps
                rows[index].targets = routine.targets
            } else {
                rows[index] = routine
            }
        } else if !PersonalDay.starterIDs.contains(routine.id) {
            rows.append(routine)
        }
        rows = PersonalDay.pinningStarters(rows)
        UserDefaults.standard.set(PersonalDay.encodeRoutines(rows), forKey: PersonalDay.gymRoutinesKey)
        routines = rows
        editingRoutine = false
    }

    private func deleteRoutine(_ id: String) {
        guard !PersonalDay.starterIDs.contains(id) else { return }
        var rows = PersonalDay.ensuredRoutines().filter { $0.id != id }
        rows = PersonalDay.pinningStarters(rows)
        UserDefaults.standard.set(PersonalDay.encodeRoutines(rows), forKey: PersonalDay.gymRoutinesKey)
        routines = rows
        editingRoutine = false
    }

    private func beginEmpty() {
        UserDefaults.standard.removeObject(forKey: PersonalDay.gymPickKey)
        showGym = true
    }
}

/// Starts a sport on the live model without making the whole workout home refresh every heart-rate tick.
private struct WorkoutLaunchButton<Label: View>: View {
    var sport: String
    var before: () -> Void = {}
    @ViewBuilder var label: () -> Label
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var router: NavRouter

    var body: some View {
        Button {
            before()
            if model.activeWorkout == nil {
                model.startWorkout(sport: sport)
            }
            if sport != "Strength" {
                router.openActiveWorkout()
            }
        } label: {
            label()
        }
        .buttonStyle(.plain)
    }
}

/// Countdown, then the same live run the rest of the app records.
struct RunStartView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var router: NavRouter
    @State private var count: Int?

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Text(count.map(String.init) ?? "Run")
                .font(.system(size: count == nil ? 34 : 96, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(NoopInk.foreground)
            if count == nil {
                Button(action: countdown) {
                    Text("Start")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(NoopInk.onForeground(scheme))
                        .frame(width: 120, height: 120)
                        .background(Circle().fill(NoopInk.foreground))
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Button("Close") { dismiss() }
                .buttonStyle(.plain)
                .foregroundStyle(NoopInk.secondary)
                .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NoopInk.canvas(scheme).ignoresSafeArea())
    }

    private func countdown() {
        count = 3
        Task {
            for n in stride(from: 3, through: 1, by: -1) {
                count = n
                try? await Task.sleep(nanoseconds: 700_000_000)
            }
            if model.activeWorkout == nil { model.startWorkout(sport: "Running") }
            router.openActiveWorkout()
            dismiss()
        }
    }
}

/// Logged gym sets, grouped by exercise. Reads the same store the session writes.
struct GymProgressScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var logs: [PersonalDay.GymSetLog] = []

    private var names: [String] {
        var seen: [String] = []
        for log in logs where !seen.contains(where: { $0.caseInsensitiveCompare(log.exercise) == .orderedSame }) {
            seen.append(log.exercise)
        }
        return seen
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if names.isEmpty {
                    NoopEmptyState(symbol: "dumbbell", title: "No sets yet")
                } else {
                    ForEach(names, id: \.self) { name in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(name)
                                .font(.system(size: 17, weight: .semibold))
                            ForEach(PersonalDay.history(exercise: name, in: logs), id: \.day) { day in
                                Text(day.sets.map { "\(LiftFormat.trim(LiftFormat.display(fromKilograms: $0.kilograms, system: .metric)))×\($0.reps)" }.joined(separator: "  "))
                                    .font(.system(size: 15))
                                    .foregroundStyle(NoopInk.secondary)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(NoopInk.canvas(scheme).ignoresSafeArea())
        .navigationTitle("Progress")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") { dismiss() }
            }
        }
        .onAppear {
            logs = PersonalDay.decodeSets(UserDefaults.standard.data(forKey: PersonalDay.gymSetsKey))
        }
    }
}
