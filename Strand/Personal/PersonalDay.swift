import Foundation
import StrandAnalytics

// Personal-day preferences for this install: a step objective, a weight check every two days,
// the sports the wearer actually does, and the gym routines they want on hand.
// Display and logging only. Nothing here changes a score, a stored metric, or a backup key.

enum PersonalDay {
    static let quietAppliedKey = "personal.quietTodayApplied"
    static let stepGoalKey = "personal.stepGoal"
    static let weightLogKey = "personal.weightLog"
    static let weightSnoozeKey = "personal.weightSnoozeDay"
    static let weightTickKey = "personal.weightTick"
    static let mySportsKey = "personal.mySports"
    static let gymRoutinesKey = "personal.gymRoutines"
    static let defaultStepGoal = 8_000
    static let weightIntervalDays = 2
    static let windsurfing = "Windsurfing"

    static let quietHiddenSections = [
        "synthesis", "heartRate", "recoveryVitals", "yourCards", "journal", "addedCards",
    ]
    static let quietKeyMetrics = ["charge", "effort", "rest", "hrv"]

    static let suggestedSports = [
        windsurfing, "Strength", "Weightlifting", "Running", "Cycling", "Walking", "HIIT", "Yoga",
    ]

    // One-time. A wearer who already hid or rearranged Today is left alone. After this runs,
    // un-hiding a section sticks, because the flag is what gates the write.
    static func applyQuietTodayIfNeeded(_ defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: quietAppliedKey) else { return }
        if (defaults.string(forKey: "today.hiddenSections") ?? "").isEmpty {
            defaults.set(quietHiddenSections.joined(separator: ","), forKey: "today.hiddenSections")
        }
        if (defaults.string(forKey: "today.keyMetrics") ?? "").isEmpty {
            defaults.set(quietKeyMetrics.joined(separator: ","), forKey: "today.keyMetrics")
        }
        defaults.set(true, forKey: quietAppliedKey)
    }

    enum StepVerdict: String, Equatable {
        case done
        case notDone
    }

    static func stepVerdict(steps: Int?, goal: Int) -> StepVerdict {
        guard let steps, goal > 0, steps >= goal else { return .notDone }
        return .done
    }

    struct WeightEntry: Codable, Equatable {
        var day: String
        var kg: Double
    }

    static func decodeWeights(_ data: Data?) -> [WeightEntry] {
        guard let data, let rows = try? JSONDecoder().decode([WeightEntry].self, from: data) else { return [] }
        return rows.filter { !$0.day.isEmpty && $0.kg.isFinite }
    }

    static func encodeWeights(_ rows: [WeightEntry]) -> Data {
        (try? JSONEncoder().encode(rows)) ?? Data()
    }

    static func latestWeight(_ rows: [WeightEntry]) -> WeightEntry? {
        rows.max { $0.day < $1.day }
    }

    // `today` and `lastDay` are yyyy-MM-dd. A snooze through today (or later) hides the ask.
    // No log yet means the ask is due. Two calendar days after the last log, it is due again.
    static func weightAskIsDue(lastDay: String?, today: String, snoozedThrough: String?,
                                intervalDays: Int = weightIntervalDays) -> Bool {
        if let snoozedThrough, snoozedThrough >= today { return false }
        guard let lastDay else { return true }
        guard let from = utcDay(lastDay), let to = utcDay(today) else { return true }
        let days = Calendar(identifier: .gregorian).dateComponents([.day], from: from, to: to).day ?? 0
        return days >= intervalDays
    }

    static func kilograms(fromEntered text: String, imperial: Bool) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value.isFinite, value > 0 else { return nil }
        let kg = imperial ? value / 2.20462 : value
        guard (25...300).contains(kg) else { return nil }
        return kg
    }

    static func recordingWeight(_ kg: Double, day: String, into rows: [WeightEntry]) -> [WeightEntry] {
        var next = rows.filter { $0.day != day }
        next.append(WeightEntry(day: day, kg: kg))
        return next.sorted { $0.day < $1.day }
    }

    static func decodeSports(_ raw: String) -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        for token in raw.split(separator: ",") {
            let name = token.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !name.contains(","), seen.insert(name.lowercased()).inserted else { continue }
            names.append(name)
        }
        return names
    }

    static func togglingSport(_ name: String, in current: [String]) -> [String] {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.contains(",") else { return current }
        if current.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return current.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        }
        return current + [trimmed]
    }

    struct GymRoutine: Codable, Equatable, Identifiable {
        var id: String
        var name: String
        var exercises: [String]
        /// Planned sets for each exercise, in the same order. Nil when the routine has no plan.
        var sets: [Int]? = nil
        /// Target reps for each exercise. The session copies these into every planned set.
        var reps: [Int]? = nil
        /// Target weight in kilograms. Nil, or a nil entry, means the user has not set one.
        var targets: [Double?]? = nil
        var day: String? = nil

        func setCount(at index: Int) -> Int? {
            guard let sets, sets.indices.contains(index), sets[index] > 0 else { return nil }
            return sets[index]
        }

        func plannedSets(at index: Int) -> Int {
            min(30, setCount(at: index) ?? PersonalDay.defaultSetCount)
        }

        func plannedReps(at index: Int) -> Int {
            if let reps, reps.indices.contains(index), (1...100).contains(reps[index]) {
                return reps[index]
            }
            return PersonalDay.defaultReps
        }

        func targetWeight(at index: Int) -> Double? {
            guard let targets, targets.indices.contains(index) else { return nil }
            guard let kilograms = targets[index], kilograms > 0, kilograms <= 500 else { return nil }
            return kilograms
        }

        func planLine(at index: Int) -> String {
            guard exercises.indices.contains(index) else { return "" }
            let name = exercises[index]
            guard let count = setCount(at: index) else { return name }
            return count == 1 ? "\(name) · 1 set" : "\(name) · \(count) sets"
        }
    }

    static let starterIDs: Set<String> = ["starter-push", "starter-pull", "starter-legs"]
    static let defaultSetCount = 3
    static let defaultReps = 10

    /// A calendar day the bot can attach to a routine. Anything else is treated as unscheduled.
    static func routineDay(_ raw: String?) -> String? {
        guard let raw, raw.count == 10, utcDay(raw) != nil else { return nil }
        return raw
    }

    /// The day's own routines when the bot set some, otherwise the unscheduled ones.
    static func routines(on day: String, in rows: [GymRoutine]) -> [GymRoutine] {
        let dated = rows.filter { $0.day == day }
        return dated.isEmpty ? rows.filter { $0.day == nil } : dated
    }

    static let starterRoutines: [GymRoutine] = [
        GymRoutine(id: "starter-push", name: "Push",
                   exercises: ["Bench press", "Overhead press", "Incline dumbbell press", "Triceps extension"],
                   sets: [3, 3, 3, 3]),
        GymRoutine(id: "starter-pull", name: "Pull",
                   exercises: ["Pull-up", "Barbell row", "Lat pulldown", "Curl"],
                   sets: [3, 3, 3, 3]),
        GymRoutine(id: "starter-legs", name: "Legs",
                   exercises: ["Squat", "Romanian deadlift", "Walking lunge", "Calf raise"],
                   sets: [3, 3, 3, 3]),
    ]

    /// Push, Pull, and Legs stay first, with their exercise list fixed.
    /// A saved plan is kept only when it still matches that list. Anything else is left as saved.
    static func pinningStarters(_ rows: [GymRoutine]) -> [GymRoutine] {
        var saved: [String: GymRoutine] = [:]
        for row in rows where starterIDs.contains(row.id) {
            saved[row.id] = row
        }
        let starters = starterRoutines.map { applyingSavedPlan($0, saved: saved[$0.id]) }
        return starters + rows.filter { !starterIDs.contains($0.id) }
    }

    /// Restores the fixed exercise list. Keeps sets, reps, and target weights when they still line up.
    static func applyingSavedPlan(_ canonical: GymRoutine, saved: GymRoutine?) -> GymRoutine {
        var next = canonical
        let count = canonical.exercises.count
        next.reps = Array(repeating: defaultReps, count: count)
        guard let saved else { return next }
        let sameList = saved.exercises.map { $0.lowercased() } == canonical.exercises.map { $0.lowercased() }
        guard sameList else { return next }
        if let sets = saved.sets, sets.count == count, sets.allSatisfy({ (1...30).contains($0) }) {
            next.sets = sets
        }
        if let reps = saved.reps, reps.count == count, reps.allSatisfy({ (1...100).contains($0) }) {
            next.reps = reps
        }
        if let targets = saved.targets, targets.count == count {
            next.targets = targets.map { value in
                guard let value, value > 0, value <= 500 else { return nil }
                return value
            }
        }
        return next
    }

    /// Reads the saved list and puts the fixed starters back if they were removed or saved without sets.
    static func ensuredRoutines(_ defaults: UserDefaults = .standard) -> [GymRoutine] {
        let stored = decodeRoutines(defaults.data(forKey: gymRoutinesKey))
        let pinned = pinningStarters(stored)
        if defaults.object(forKey: gymRoutinesKey) == nil || pinned != stored {
            defaults.set(encodeRoutines(pinned), forKey: gymRoutinesKey)
        }
        return pinned
    }

    static func decodeRoutines(_ data: Data?) -> [GymRoutine] {
        guard let data, let rows = try? JSONDecoder().decode([GymRoutine].self, from: data) else { return [] }
        return rows.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    static func encodeRoutines(_ rows: [GymRoutine]) -> Data {
        (try? JSONEncoder().encode(rows)) ?? Data()
    }

    static func exercises(fromLines text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// The routine Leonardo picked for one calendar day, and whether that session is being tracked.
    struct GymPick: Codable, Equatable {
        var day: String
        var routineId: String
        var exercise: String
        var tracking: Bool
        var finished: Bool
    }

    /// One logged set. Weight is stored in kilograms. `index` is the set number in that exercise, starting at 0.
    struct GymSetLog: Codable, Equatable, Identifiable {
        var id: String
        var day: String
        var exercise: String
        var reps: Int
        var kilograms: Double
        var index: Int? = nil
    }

    struct GymDaySets: Equatable {
        var day: String
        var sets: [GymSetLog]
    }

    static let gymPickKey = "personal.gymPick"
    static let gymSetsKey = "personal.gymSets"

    /// Undated routines, plus any the bot attached to this day. Other days stay out of the picker.
    static func choosableRoutines(on day: String, in rows: [GymRoutine]) -> [GymRoutine] {
        rows.filter { $0.day == nil || $0.day == day }
    }

    static func decodePick(_ data: Data?) -> GymPick? {
        guard let data, let pick = try? JSONDecoder().decode(GymPick.self, from: data) else { return nil }
        guard !pick.day.isEmpty, !pick.routineId.isEmpty else { return nil }
        return pick
    }

    static func encodePick(_ pick: GymPick) -> Data {
        (try? JSONEncoder().encode(pick)) ?? Data()
    }

    static func choosing(_ routine: GymRoutine, day: String) -> GymPick {
        GymPick(day: day, routineId: routine.id, exercise: routine.exercises.first ?? "",
                tracking: false, finished: false)
    }

    static func beginTracking(_ pick: GymPick, exercise: String) -> GymPick {
        var next = pick
        let name = exercise.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { next.exercise = name }
        next.tracking = true
        next.finished = false
        return next
    }

    static func focusing(_ exercise: String, in pick: GymPick) -> GymPick {
        var next = pick
        let name = exercise.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return pick }
        next.exercise = name
        return next
    }

    static func finishing(_ pick: GymPick) -> GymPick {
        var next = pick
        next.tracking = false
        next.finished = true
        return next
    }

    static func decodeSets(_ data: Data?) -> [GymSetLog] {
        guard let data, let rows = try? JSONDecoder().decode([GymSetLog].self, from: data) else { return [] }
        return rows.filter { set in
            (1...100).contains(set.reps) && set.kilograms >= 0 && set.kilograms <= 500
                && !set.day.isEmpty && !set.exercise.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    static func encodeSets(_ rows: [GymSetLog]) -> Data {
        (try? JSONEncoder().encode(rows)) ?? Data()
    }

    static func loggingSet(exercise: String, reps: Int, kilograms: Double, day: String,
                           id: String = UUID().uuidString, index: Int? = nil, into logs: [GymSetLog]) -> [GymSetLog] {
        let name = exercise.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !day.isEmpty, (1...100).contains(reps), kilograms >= 0, kilograms <= 500 else {
            return logs
        }
        return logs + [GymSetLog(id: id, day: day, exercise: name, reps: reps, kilograms: kilograms, index: index)]
    }

    /// Replaces the weight and reps of one logged set. An out-of-range edit leaves the log unchanged.
    static func replacingSet(id: String, reps: Int, kilograms: Double, in logs: [GymSetLog]) -> [GymSetLog] {
        guard (1...100).contains(reps), kilograms >= 0, kilograms <= 500 else { return logs }
        return logs.map { set in
            guard set.id == id else { return set }
            var copy = set
            copy.reps = reps
            copy.kilograms = kilograms
            return copy
        }
    }

    static func removingSet(id: String, in logs: [GymSetLog]) -> [GymSetLog] {
        logs.filter { $0.id != id }
    }

    /// Today's sets for one exercise, in set order. Older logs with no index keep the order they were logged.
    static func sessionSets(exercise: String, day: String, in logs: [GymSetLog]) -> [GymSetLog] {
        let name = exercise.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !day.isEmpty else { return [] }
        let matching = logs.filter {
            $0.day == day && $0.exercise.caseInsensitiveCompare(name) == .orderedSame
        }
        var placed: [Int: GymSetLog] = [:]
        var loose: [GymSetLog] = []
        for set in matching {
            if let index = set.index, placed[index] == nil {
                placed[index] = set
            } else {
                loose.append(set)
            }
        }
        var slot = 0
        for var set in loose {
            while placed[slot] != nil { slot += 1 }
            set.index = slot
            placed[slot] = set
            slot += 1
        }
        return placed.keys.sorted().compactMap { placed[$0] }
    }

    /// The same set number from the most recent earlier day, when one was logged.
    static func previousSet(exercise: String, index: Int, today: String, in logs: [GymSetLog]) -> GymSetLog? {
        guard index >= 0 else { return nil }
        let name = exercise.trimmingCharacters(in: .whitespaces)
        let days = Set(logs.filter {
            $0.exercise.caseInsensitiveCompare(name) == .orderedSame && $0.day < today
        }.map(\.day))
        guard let day = days.sorted().last else { return nil }
        return sessionSets(exercise: name, day: day, in: logs).first { $0.index == index }
    }

    /// The day's effort from the heart-rate score and the efforts of the sessions themselves.
    ///
    /// Session scores sit on the same 0–100 log scale as the day, so they are turned back into load,
    /// added, and mapped again. A day score that already includes those sessions stays when it is
    /// higher. Nil only when neither source has a number.
    static func dayEffort(day: Double?, sessions: [Double]) -> Double? {
        let loads = sessions.filter { $0.isFinite && $0 > 0 }
        let fromSessions: Double? = loads.isEmpty ? nil : StrainScorer.trimpToStrain(loads.reduce(0) { $0 + strainLoad($1) })
        switch (day, fromSessions) {
        case (nil, nil): return nil
        case (let scored?, nil): return scored
        case (nil, let sessions?): return sessions
        case (let scored?, let sessions?): return max(scored, sessions)
        }
    }

    /// Inverse of `StrainScorer.trimpToStrain` on the stored 0–100 scale.
    private static func strainLoad(_ strain: Double) -> Double {
        let score = min(StrainScorer.maxStrain, max(0, strain))
        if score <= 0 { return 0 }
        return exp(score * log(StrainScorer.strainDenominator) / StrainScorer.maxStrain) - 1
    }

    /// Sets for one exercise, oldest day first, so a later session can show the lift across days.
    static func history(exercise: String, in logs: [GymSetLog]) -> [GymDaySets] {
        let name = exercise.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return [] }
        let matching = logs.filter { $0.exercise.caseInsensitiveCompare(name) == .orderedSame }
        return Array(Set(matching.map(\.day))).sorted().map { day in
            GymDaySets(day: day, sets: matching.filter { $0.day == day })
        }
    }

    static func utcDay(_ day: String) -> Date? {
        let parts = day.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else {
            return nil
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return cal.date(from: DateComponents(year: y, month: m, day: d))
    }

    static func todayKey(_ date: Date = Date(), calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
