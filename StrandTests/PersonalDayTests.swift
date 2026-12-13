import XCTest

final class PersonalDayTests: XCTestCase {
    func testStepVerdict() {
        XCTAssertEqual(PersonalDay.stepVerdict(steps: 8000, goal: 8000), .done)
        XCTAssertEqual(PersonalDay.stepVerdict(steps: 7999, goal: 8000), .notDone)
        XCTAssertEqual(PersonalDay.stepVerdict(steps: nil, goal: 8000), .notDone)
        XCTAssertEqual(PersonalDay.stepVerdict(steps: 100, goal: 0), .notDone)
    }

    func testWeightAskEveryTwoDays() {
        XCTAssertTrue(PersonalDay.weightAskIsDue(lastDay: nil, today: "2026-12-12", snoozedThrough: nil))
        XCTAssertFalse(PersonalDay.weightAskIsDue(lastDay: "2026-12-12", today: "2026-12-12", snoozedThrough: nil))
        XCTAssertFalse(PersonalDay.weightAskIsDue(lastDay: "2026-12-11", today: "2026-12-12", snoozedThrough: nil))
        XCTAssertTrue(PersonalDay.weightAskIsDue(lastDay: "2026-12-10", today: "2026-12-12", snoozedThrough: nil))
        XCTAssertFalse(PersonalDay.weightAskIsDue(lastDay: "2026-12-01", today: "2026-12-12", snoozedThrough: "2026-12-12"))
        XCTAssertTrue(PersonalDay.weightAskIsDue(lastDay: "2026-12-01", today: "2026-12-12", snoozedThrough: "2026-12-11"))
    }

    func testWeightEntryParsing() {
        XCTAssertEqual(PersonalDay.kilograms(fromEntered: "80", imperial: false) ?? 0, 80, accuracy: 0.001)
        XCTAssertEqual(PersonalDay.kilograms(fromEntered: "176.4", imperial: true) ?? 0, 80, accuracy: 0.05)
        XCTAssertNil(PersonalDay.kilograms(fromEntered: "10", imperial: false))
        XCTAssertNil(PersonalDay.kilograms(fromEntered: "", imperial: false))
    }

    func testWindsurfingToggle() {
        let on = PersonalDay.togglingSport("Windsurfing", in: [])
        XCTAssertEqual(on, ["Windsurfing"])
        XCTAssertEqual(PersonalDay.togglingSport("windsurfing", in: on), [])
    }

    func testRoutineLines() {
        XCTAssertEqual(PersonalDay.exercises(fromLines: " Bench \n\nRow\n"), ["Bench", "Row"])
    }

    func testQuietTodayDoesNotOverrideACustomLayout() {
        let defaults = UserDefaults(suiteName: "PersonalDayTests.quiet")!
        defaults.removePersistentDomain(forName: "PersonalDayTests.quiet")
        defaults.set("hero", forKey: "today.hiddenSections")
        PersonalDay.applyQuietTodayIfNeeded(defaults)
        XCTAssertEqual(defaults.string(forKey: "today.hiddenSections"), "hero")
        XCTAssertTrue(defaults.bool(forKey: PersonalDay.quietAppliedKey))
        defaults.set(false, forKey: PersonalDay.quietAppliedKey)
        defaults.removeObject(forKey: "today.hiddenSections")
        defaults.removeObject(forKey: "today.keyMetrics")
        PersonalDay.applyQuietTodayIfNeeded(defaults)
        XCTAssertEqual(defaults.string(forKey: "today.hiddenSections"),
                       PersonalDay.quietHiddenSections.joined(separator: ","))
        XCTAssertEqual(defaults.string(forKey: "today.keyMetrics"),
                       PersonalDay.quietKeyMetrics.joined(separator: ","))
    }
}
