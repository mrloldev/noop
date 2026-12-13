import XCTest

final class FoodLogTests: XCTestCase {
    func testMealTotalsAndWorkoutOut() {
        let rows = [
            FoodEntry(id: "a", day: "2026-12-12", name: "Eggs", kcal: 155, protein: 13, carbs: 1, fat: 11, fiber: 0),
            FoodEntry(id: "b", day: "2026-12-12", name: "Oats", kcal: 150, protein: 5, carbs: 27, fat: 3, fiber: 4),
            FoodEntry(id: "c", day: "2026-12-11", name: "Rice", kcal: 200, protein: 4, carbs: 45, fat: 0, fiber: 1),
        ]
        let today = FoodLog.totals(on: "2026-12-12", in: rows)
        XCTAssertEqual(today.kcal, 305)
        XCTAssertEqual(today.protein, 18)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let start = 1_765_584_000
        let day = PersonalDay.todayKey(Date(timeIntervalSince1970: TimeInterval(start)), calendar: calendar)
        let out = FoodLog.workoutKcal([
            WorkoutEnergy(startTs: start, kcal: 400),
            WorkoutEnergy(startTs: start, kcal: nil),
        ], day: day, calendar: calendar)
        XCTAssertEqual(out, 400)
    }

    func testLabelAndCodeParsing() {
        let label = """
        Calories 250
        Total Fat 8g
        Total Carbohydrate 30g
        Dietary Fiber 4g
        Protein 12g
        """
        let draft = FoodLog.labelDraft(from: label)
        XCTAssertEqual(draft?.macros.kcal, 250)
        XCTAssertEqual(draft?.macros.protein, 12)
        XCTAssertEqual(draft?.macros.carbs, 30)
        XCTAssertEqual(draft?.macros.fat, 8)
        XCTAssertEqual(draft?.macros.fiber, 4)
        let json = """
        {"product":{"product_name":"Yogurt","nutriments":{"energy-kcal_serving":100,"proteins_serving":17,"carbohydrates_serving":6,"fat_serving":1,"fiber_serving":0}}}
        """.data(using: .utf8)!
        XCTAssertEqual(FoodLog.draft(fromOpenFoodFacts: json)?.name, "Yogurt")
        XCTAssertEqual(FoodLog.draft(fromOpenFoodFacts: json)?.macros.kcal, 100)
        XCTAssertEqual(FoodLog.digits(in: "0 123456789012 3"), "01234567890123")
        XCTAssertNil(FoodLog.digits(in: "abc"))
    }

    func testGrokBotLink() {
        XCTAssertEqual(GrokBotLink.botID(from: "https://x.ai/bot/abc_123"), "abc_123")
        XCTAssertEqual(GrokBotLink.botID(from: "grokbot://app/v1/agent?id=mygrok1"), "mygrok1")
        XCTAssertEqual(GrokBotLink.botID(from: "mygrok1"), "mygrok1")
        XCTAssertNil(GrokBotLink.botID(from: "sk-proj.secret"))
        let url = GrokBotLink.promptURL(id: "mygrok1", text: "How is today?")
        XCTAssertEqual(url?.scheme, "grokbot")
        XCTAssertTrue(url?.absoluteString.contains("id=mygrok1") == true)
    }
}
