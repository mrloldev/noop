import Foundation

// Snapshot and writes for the Grok connector. The phone builds the snapshot from its
// own store and applies each write the bot makes. The Mac connector only relays them.

enum FitnessLive {
    static var steps: Int?
    static var sleepMinutes: Int?

    static func note(steps: Int?, sleep: Int?) {
        if let steps { self.steps = steps }
        if let sleep { self.sleepMinutes = sleep }
    }
}

enum FitnessBridge {
    static let tokenKey = "personal.grokConnectorToken"
    static let appliedSeqKey = "personal.grokAppliedSeq"
    static let tickKey = "personal.fitnessTick"
    static let alarmOnKey = "behavior.smartAlarmEnabled"
    static let alarmMinutesKey = "behavior.smartAlarmMinutes"
    static let serviceType = "_noopgrok._tcp"

    struct AlarmUpdate: Equatable {
        var enabled: Bool
        var minutes: Int
    }

    struct RoutineWrite: Codable, Equatable {
        var name: String
        var exercises: [String]
        var day: String? = nil
    }

    struct Write: Codable, Equatable {
        var seq: Int
        var name: String
        var goal: Int? = nil
        var kcal: Int? = nil
        var protein: Int? = nil
        var carbs: Int? = nil
        var fat: Int? = nil
        var fiber: Int? = nil
        var enabled: Bool? = nil
        var hour: Int? = nil
        var minute: Int? = nil
        var routines: [RoutineWrite]? = nil
    }

    struct FoodBite: Codable, Equatable {
        var day: String
        var name: String
        var kcal: Int
        var protein: Int
        var carbs: Int
        var fat: Int
        var fiber: Int
    }

    struct LoggedWorkout: Equatable {
        var startTs: Int
        var sport: String
        var durationS: Double?
        var energyKcal: Double?
    }

    struct WorkoutBite: Codable, Equatable {
        var sport: String
        var start: String
        var minutes: Int?
        var kcal: Int?
    }

    struct AlarmBite: Codable, Equatable {
        var enabled: Bool
        var hour: Int
        var minute: Int
    }

    struct Snapshot: Codable, Equatable {
        var day: String
        var syncedAt: String
        var steps: Int?
        var stepGoal: Int
        var stepVerdict: String
        var sleepMinutes: Int?
        var caloriesIn: Int
        var caloriesOut: Int
        var protein: Int
        var carbs: Int
        var fat: Int
        var fiber: Int
        var mealGoals: MealGoals
        var foods: [FoodBite]
        var weightKg: Double?
        var alarm: AlarmBite
        var sports: [String]
        var routines: [RoutineWrite]
        var workouts: [WorkoutBite]
    }

    /// An empty write clears every routine. A write with no days replaces the unscheduled
    /// library and leaves dated routines in place. A day replaces only that day.
    static func mergedRoutines(existing: [PersonalDay.GymRoutine],
                               incoming: [PersonalDay.GymRoutine],
                               cleared: Bool) -> [PersonalDay.GymRoutine] {
        if cleared { return [] }
        if incoming.allSatisfy({ $0.day == nil }) {
            return existing.filter { $0.day != nil } + incoming
        }
        let days = Set(incoming.compactMap(\.day))
        let replacesUndated = incoming.contains { $0.day == nil }
        let kept = existing.filter { routine in
            if let day = routine.day { return !days.contains(day) }
            return !replacesUndated
        }
        return kept + incoming
    }

    static func clampStep(_ goal: Int) -> Int { min(40_000, max(1_000, goal)) }
    static func clampKcal(_ value: Int) -> Int { min(20_000, max(0, value)) }
    static func clampMacro(_ value: Int) -> Int { min(2_000, max(0, value)) }

    static func snapshot(day: String, now: Date, steps: Int?, sleepMinutes: Int?,
                         workouts: [LoggedWorkout], profileKg: Double,
                         defaults: UserDefaults, calendar: Calendar = .current) -> Snapshot {
        let goals = FoodLog.decodeGoals(defaults.string(forKey: FoodLog.goalsKey) ?? "")
        let entries = FoodLog.decodeEntries(defaults.string(forKey: FoodLog.entriesKey) ?? "")
        let eaten = FoodLog.totals(on: day, in: entries)
        let energy = workouts.map { WorkoutEnergy(startTs: $0.startTs, kcal: $0.energyKcal) }
        let logged = PersonalDay.latestWeight(PersonalDay.decodeWeights(defaults.data(forKey: PersonalDay.weightLogKey)))
        let weight = logged?.kg ?? (profileKg > 0 ? profileKg : nil)
        let minutes = defaults.object(forKey: alarmMinutesKey) as? Int ?? (7 * 60)
        let routines = PersonalDay.decodeRoutines(defaults.data(forKey: PersonalDay.gymRoutinesKey))
        let cutoffDate = calendar.date(byAdding: .day, value: -6, to: now) ?? now
        let cutoff = PersonalDay.todayKey(cutoffDate, calendar: calendar)
        let foods = entries
            .filter { $0.day >= cutoff }
            .sorted { $0.day > $1.day }
            .prefix(40)
            .map { FoodBite(day: $0.day, name: $0.name, kcal: $0.kcal, protein: $0.protein,
                            carbs: $0.carbs, fat: $0.fat, fiber: $0.fiber) }
        let recent = workouts
            .filter { $0.startTs >= Int(now.timeIntervalSince1970) - 14 * 86_400 }
            .sorted { $0.startTs > $1.startTs }
            .prefix(30)
            .map { bite($0) }
        return Snapshot(
            day: day,
            syncedAt: iso(now),
            steps: steps,
            stepGoal: defaults.object(forKey: PersonalDay.stepGoalKey) as? Int ?? PersonalDay.defaultStepGoal,
            stepVerdict: PersonalDay.stepVerdict(steps: steps, goal: defaults.object(forKey: PersonalDay.stepGoalKey) as? Int ?? PersonalDay.defaultStepGoal).rawValue,
            sleepMinutes: sleepMinutes,
            caloriesIn: eaten.kcal,
            caloriesOut: FoodLog.workoutKcal(energy, day: day, calendar: calendar),
            protein: eaten.protein,
            carbs: eaten.carbs,
            fat: eaten.fat,
            fiber: eaten.fiber,
            mealGoals: goals,
            foods: Array(foods),
            weightKg: weight,
            alarm: AlarmBite(enabled: defaults.bool(forKey: alarmOnKey),
                             hour: minutes / 60, minute: minutes % 60),
            sports: PersonalDay.decodeSports(defaults.string(forKey: PersonalDay.mySportsKey) ?? ""),
            routines: routines.map { RoutineWrite(name: $0.name, exercises: $0.exercises, day: $0.day) },
            workouts: Array(recent))
    }

    // Applies the bot's writes onto the same keys the screens read. An alarm change is
    // returned so the live alarm store can re-arm; the defaults write is what a relaunch sees.
    @discardableResult
    static func apply(_ writes: [Write], defaults: UserDefaults) -> AlarmUpdate? {
        var alarm: AlarmUpdate?
        var applied = false
        for write in writes {
            switch write.name {
            case "set_step_goal":
                guard let goal = write.goal else { continue }
                defaults.set(clampStep(goal), forKey: PersonalDay.stepGoalKey)
                applied = true
            case "set_meal_goals":
                var goals = FoodLog.decodeGoals(defaults.string(forKey: FoodLog.goalsKey) ?? "")
                if let kcal = write.kcal { goals.kcal = clampKcal(kcal) }
                if let protein = write.protein { goals.protein = clampMacro(protein) }
                if let carbs = write.carbs { goals.carbs = clampMacro(carbs) }
                if let fat = write.fat { goals.fat = clampMacro(fat) }
                if let fiber = write.fiber { goals.fiber = clampMacro(fiber) }
                defaults.set(FoodLog.encodeGoals(goals), forKey: FoodLog.goalsKey)
                applied = true
            case "set_gym_routines":
                let existing = PersonalDay.decodeRoutines(defaults.data(forKey: PersonalDay.gymRoutinesKey))
                let incoming = (write.routines ?? []).prefix(20).compactMap { item -> PersonalDay.GymRoutine? in
                    let name = clip(item.name, 80)
                    let exercises = item.exercises.prefix(40).map { clip($0, 80) }.filter { !$0.isEmpty }
                    guard !name.isEmpty, !exercises.isEmpty else { return nil }
                    let day = PersonalDay.routineDay(item.day)
                    let id = existing.first {
                        $0.day == day && $0.name.caseInsensitiveCompare(name) == .orderedSame
                    }?.id ?? UUID().uuidString
                    return PersonalDay.GymRoutine(id: id, name: name, exercises: exercises, day: day)
                }
                let rows = mergedRoutines(existing: existing, incoming: incoming, cleared: (write.routines ?? []).isEmpty)
                defaults.set(PersonalDay.encodeRoutines(rows), forKey: PersonalDay.gymRoutinesKey)
                applied = true
            case "set_wake_alarm":
                var current = alarm ?? AlarmUpdate(
                    enabled: defaults.bool(forKey: alarmOnKey),
                    minutes: defaults.object(forKey: alarmMinutesKey) as? Int ?? (7 * 60))
                if let enabled = write.enabled { current.enabled = enabled }
                if write.hour != nil || write.minute != nil {
                    let hour = min(23, max(0, write.hour ?? (current.minutes / 60)))
                    let minute = min(59, max(0, write.minute ?? (current.minutes % 60)))
                    current.minutes = hour * 60 + minute
                }
                defaults.set(current.enabled, forKey: alarmOnKey)
                defaults.set(current.minutes, forKey: alarmMinutesKey)
                alarm = current
                applied = true
            default:
                break
            }
        }
        if applied {
            defaults.set(defaults.integer(forKey: tickKey) + 1, forKey: tickKey)
        }
        return alarm
    }

    private static func bite(_ row: LoggedWorkout) -> WorkoutBite {
        let minutes = row.durationS.flatMap { $0 > 0 ? Int(($0 / 60).rounded()) : nil }
        let kcal = row.energyKcal.flatMap { $0 > 0 ? Int($0.rounded()) : nil }
        return WorkoutBite(sport: row.sport, start: iso(Date(timeIntervalSince1970: TimeInterval(row.startTs))),
                           minutes: minutes, kcal: kcal)
    }

    private static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private static func clip(_ text: String, _ limit: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        return String(trimmed.prefix(limit))
    }
}
