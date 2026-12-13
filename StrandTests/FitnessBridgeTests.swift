import XCTest

final class FitnessBridgeTests: XCTestCase {
    func testWritesLandOnTheSameKeysTheScreensRead() {
        let suite = "fitness-bridge-test"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let alarm = FitnessBridge.apply([
            FitnessBridge.Write(seq: 1, name: "set_step_goal", goal: 50),
            FitnessBridge.Write(seq: 2, name: "set_meal_goals", kcal: 2400, protein: 180),
            FitnessBridge.Write(seq: 3, name: "set_gym_routines", routines: [
                FitnessBridge.RoutineWrite(name: " Push ", exercises: [" Bench press ", " "]),
            ]),
            FitnessBridge.Write(seq: 4, name: "set_wake_alarm", enabled: true, hour: 6, minute: 15),
        ], defaults: defaults)
        XCTAssertEqual(defaults.integer(forKey: PersonalDay.stepGoalKey), 1000)
        let goals = FoodLog.decodeGoals(defaults.string(forKey: FoodLog.goalsKey) ?? "")
        XCTAssertEqual(goals.kcal, 2400)
        XCTAssertEqual(goals.protein, 180)
        XCTAssertEqual(goals.carbs, MealGoals.standard.carbs)
        let routines = PersonalDay.decodeRoutines(defaults.data(forKey: PersonalDay.gymRoutinesKey))
        XCTAssertEqual(routines.map(\.name), ["Push"])
        XCTAssertEqual(routines.first?.exercises, ["Bench press"])
        XCTAssertEqual(alarm?.enabled, true)
        XCTAssertEqual(alarm?.minutes, 6 * 60 + 15)
        XCTAssertEqual(defaults.integer(forKey: FitnessBridge.tickKey), 1)
        defaults.removePersistentDomain(forName: suite)
    }

    func testADayRoutineLeavesTheOtherDays() {
        let suite = "fitness-bridge-days"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let prior = PersonalDay.GymRoutine(id: "a", name: "Push", exercises: ["Bench press"], day: "2026-12-11")
        defaults.set(PersonalDay.encodeRoutines([prior]), forKey: PersonalDay.gymRoutinesKey)
        FitnessBridge.apply([
            FitnessBridge.Write(seq: 1, name: "set_gym_routines", routines: [
                FitnessBridge.RoutineWrite(name: "Pull", exercises: ["Row"], day: "2026-12-12"),
            ]),
        ], defaults: defaults)
        let routines = PersonalDay.decodeRoutines(defaults.data(forKey: PersonalDay.gymRoutinesKey))
        XCTAssertEqual(routines.map(\.name), ["Push", "Pull"])
        XCTAssertEqual(routines.map(\.day), ["2026-12-11", "2026-12-12"])
        XCTAssertEqual(PersonalDay.routines(on: "2026-12-12", in: routines).map(\.name), ["Pull"])
        defaults.removePersistentDomain(forName: suite)
    }

    func testGymHistoryGroupsWeightAndRepsByDay() {
        let first = PersonalDay.loggingSet(exercise: "Squat", reps: 8, kilograms: 80,
                                           day: "2026-12-10", id: "a", into: [])
        let second = PersonalDay.loggingSet(exercise: " squat ", reps: 6, kilograms: 85,
                                            day: "2026-12-12", id: "b", into: first)
        let kept = PersonalDay.loggingSet(exercise: "Squat", reps: 0, kilograms: 80,
                                          day: "2026-12-12", id: "c", into: second)
        let history = PersonalDay.history(exercise: "Squat", in: kept)
        XCTAssertEqual(history.map(\.day), ["2026-12-10", "2026-12-12"])
        XCTAssertEqual(history[0].sets.map(\.reps), [8])
        XCTAssertEqual(history[1].sets.map(\.kilograms), [85])
        let pick = PersonalDay.beginTracking(
            PersonalDay.choosing(PersonalDay.GymRoutine(id: "legs", name: "Legs", exercises: ["Squat"]),
                                 day: "2026-12-12"),
            exercise: "Squat")
        XCTAssertTrue(pick.tracking)
        XCTAssertEqual(PersonalDay.finishing(pick).finished, true)
    }

    func testEachGymSetKeepsItsOwnWeightAndReps() {
        let older = PersonalDay.loggingSet(exercise: "Squat", reps: 8, kilograms: 80,
                                           day: "2026-12-10", id: "old", index: 0, into: [])
        let first = PersonalDay.loggingSet(exercise: "Squat", reps: 5, kilograms: 100,
                                           day: "2026-12-12", id: "a", index: 0, into: older)
        let second = PersonalDay.loggingSet(exercise: "Squat", reps: 4, kilograms: 110,
                                            day: "2026-12-12", id: "b", index: 1, into: first)
        let today = PersonalDay.sessionSets(exercise: "Squat", day: "2026-12-12", in: second)
        XCTAssertEqual(today.map(\.index), [0, 1])
        XCTAssertEqual(today.map(\.kilograms), [100, 110])
        let previous = PersonalDay.previousSet(exercise: "Squat", index: 0, today: "2026-12-12", in: second)
        XCTAssertEqual(previous?.kilograms, 80)
        XCTAssertEqual(previous?.reps, 8)
        XCTAssertNil(PersonalDay.previousSet(exercise: "Squat", index: 1, today: "2026-12-12", in: second))
        let changed = PersonalDay.replacingSet(id: "a", reps: 6, kilograms: 105, in: second)
        XCTAssertEqual(changed.first { $0.id == "a" }?.reps, 6)
        XCTAssertEqual(changed.first { $0.id == "a" }?.kilograms, 105)
        let kept = PersonalDay.replacingSet(id: "a", reps: 0, kilograms: 105, in: changed)
        XCTAssertEqual(kept.first { $0.id == "a" }?.reps, 6)
        let removed = PersonalDay.removingSet(id: "a", in: kept)
        XCTAssertEqual(removed.map(\.id), ["old", "b"])
        let legacy = PersonalDay.loggingSet(exercise: "Curl", reps: 10, kilograms: 20,
                                            day: "2026-12-12", id: "c", into: [])
        XCTAssertEqual(PersonalDay.sessionSets(exercise: "Curl", day: "2026-12-12", in: legacy).first?.index, 0)
    }

    func testStarterRoutinesStayAndCarrySetsWithoutWeights() {
        let stripped = PersonalDay.GymRoutine(id: "starter-push", name: "Push", exercises: ["Bench press"])
        let custom = PersonalDay.GymRoutine(id: "mine", name: "Arms", exercises: ["Curl"])
        let pinned = PersonalDay.pinningStarters([custom, stripped])
        XCTAssertEqual(pinned.map(\.id), ["starter-push", "starter-pull", "starter-legs", "mine"])
        XCTAssertEqual(pinned[0].sets, [3, 3, 3, 3])
        XCTAssertEqual(pinned[0].planLine(at: 0), "Bench press · 3 sets")
        XCTAssertFalse(pinned[0].planLine(at: 0).contains("kg"))
        XCTAssertFalse(pinned[0].planLine(at: 0).contains("lb"))
    }

    func testDayEffortUsesSessionsWhenTheDayScoreIsBehind() {
        XCTAssertNil(PersonalDay.dayEffort(day: nil, sessions: []))
        XCTAssertEqual(PersonalDay.dayEffort(day: 12, sessions: []), 12)
        let one = PersonalDay.dayEffort(day: nil, sessions: [40])!
        XCTAssertEqual(one, 40, accuracy: 0.05)
        let both = PersonalDay.dayEffort(day: nil, sessions: [40, 40])!
        XCTAssertGreaterThan(both, 40)
        XCTAssertLessThan(both, 80)
        XCTAssertEqual(PersonalDay.dayEffort(day: 55, sessions: [20]), 55)
        XCTAssertEqual(PersonalDay.dayEffort(day: 10, sessions: [40])!, one, accuracy: 0.05)
    }

    func testSnapshotCarriesTodayAndRecentWork() {
        let suite = "fitness-bridge-snapshot"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defaults.set(8000, forKey: PersonalDay.stepGoalKey)
        defaults.set("Windsurfing,Strength", forKey: PersonalDay.mySportsKey)
        let foods = [
            FoodEntry(id: "a", day: "2026-12-12", name: "Eggs", kcal: 155, protein: 13, carbs: 1, fat: 11, fiber: 0),
        ]
        defaults.set(FoodLog.encodeEntries(foods), forKey: FoodLog.entriesKey)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let now = Date(timeIntervalSince1970: 1_765_584_000)
        let day = PersonalDay.todayKey(now, calendar: calendar)
        let snapshot = FitnessBridge.snapshot(
            day: day, now: now, steps: 9000, sleepMinutes: 430,
            workouts: [FitnessBridge.LoggedWorkout(startTs: 1_765_584_000, sport: "Windsurfing",
                                                   durationS: 5400, energyKcal: 500)],
            profileKg: 80, defaults: defaults, calendar: calendar)
        XCTAssertEqual(snapshot.stepVerdict, "done")
        XCTAssertEqual(snapshot.caloriesIn, 155)
        XCTAssertEqual(snapshot.caloriesOut, 500)
        XCTAssertEqual(snapshot.sleepMinutes, 430)
        XCTAssertEqual(snapshot.foods.first?.name, "Eggs")
        XCTAssertEqual(snapshot.sports, ["Windsurfing", "Strength"])
        XCTAssertEqual(snapshot.workouts.first?.sport, "Windsurfing")
        XCTAssertEqual(snapshot.workouts.first?.minutes, 90)
        XCTAssertEqual(snapshot.workouts.first?.kcal, 500)
        XCTAssertEqual(snapshot.weightKg, 80)
        defaults.removePersistentDomain(forName: suite)
    }
}
