import Foundation

// Local meal log for this install. Photos are not stored. A product-code lookup is the
// only request that leaves the phone, and only when the wearer scans a code.

struct FoodMacros: Equatable {
    var kcal: Int
    var protein: Int
    var carbs: Int
    var fat: Int
    var fiber: Int

    static let zero = FoodMacros(kcal: 0, protein: 0, carbs: 0, fat: 0, fiber: 0)

    var isEmpty: Bool { kcal == 0 && protein == 0 && carbs == 0 && fat == 0 && fiber == 0 }
}

struct FoodDraft: Equatable, Identifiable {
    var id = UUID().uuidString
    var name: String
    var macros: FoodMacros
    var note: String
    var ingredients: String = ""
}

struct FoodEntry: Codable, Equatable, Identifiable {
    var id: String
    var day: String
    var name: String
    var kcal: Int
    var protein: Int
    var carbs: Int
    var fat: Int
    var fiber: Int
}

struct FoodTemplate: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var kcal: Int
    var protein: Int
    var carbs: Int
    var fat: Int
    var fiber: Int
    var frequent: Bool
    var code: String?
}

struct MealGoals: Codable, Equatable {
    var kcal: Int
    var protein: Int
    var carbs: Int
    var fat: Int
    var fiber: Int

    static let standard = MealGoals(kcal: 2200, protein: 160, carbs: 220, fat: 70, fiber: 30)
}

struct WorkoutEnergy: Equatable {
    var startTs: Int
    var kcal: Double?
}

enum FoodLog {
    static let entriesKey = "personal.foodEntries"
    static let templatesKey = "personal.foodTemplates"
    static let goalsKey = "personal.mealGoals"

    static let pantry: [FoodTemplate] = [
        item("Chicken breast", 165, 31, 0, 4, 0),
        item("Salmon", 208, 20, 0, 13, 0),
        item("Eggs", 155, 13, 1, 11, 0),
        item("Greek yogurt", 100, 17, 6, 1, 0),
        item("Whey shake", 120, 24, 3, 2, 0),
        item("Oats", 150, 5, 27, 3, 4),
        item("Rice", 206, 4, 45, 0, 1),
        item("Pasta", 220, 8, 43, 1, 2),
        item("Sweet potato", 112, 2, 26, 0, 4),
        item("Broccoli", 55, 4, 11, 1, 5),
        item("Salad", 80, 3, 10, 3, 3),
        item("Banana", 105, 1, 27, 0, 3),
        item("Apple", 95, 0, 25, 0, 4),
        item("Avocado", 160, 2, 9, 15, 7),
        item("Peanut butter", 190, 7, 7, 16, 2),
        item("Bread", 80, 3, 14, 1, 1),
        item("Bagel", 270, 10, 53, 2, 2),
        item("Pizza slice", 285, 12, 36, 10, 2),
        item("Burger", 354, 17, 29, 17, 1),
        item("Tuna", 120, 26, 0, 1, 0),
        item("Milk", 150, 8, 12, 8, 0),
        item("Coffee", 5, 0, 0, 0, 0),
    ]

    static func decodeEntries(_ raw: String) -> [FoodEntry] {
        guard let data = raw.data(using: .utf8),
              let rows = try? JSONDecoder().decode([FoodEntry].self, from: data) else { return [] }
        return rows.filter { !$0.day.isEmpty && !$0.name.isEmpty }
    }

    static func encodeEntries(_ rows: [FoodEntry]) -> String {
        guard let data = try? JSONEncoder().encode(rows) else { return "[]" }
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    static func decodeTemplates(_ raw: String) -> [FoodTemplate] {
        guard let data = raw.data(using: .utf8),
              let rows = try? JSONDecoder().decode([FoodTemplate].self, from: data) else { return [] }
        return rows.filter { !$0.name.isEmpty }
    }

    static func encodeTemplates(_ rows: [FoodTemplate]) -> String {
        guard let data = try? JSONEncoder().encode(rows) else { return "[]" }
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    static func decodeGoals(_ raw: String) -> MealGoals {
        guard let data = raw.data(using: .utf8),
              let goals = try? JSONDecoder().decode(MealGoals.self, from: data) else { return .standard }
        return sanitizeGoals(goals)
    }

    static func encodeGoals(_ goals: MealGoals) -> String {
        let clean = sanitizeGoals(goals)
        guard let data = try? JSONEncoder().encode(clean) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func totals(on day: String, in rows: [FoodEntry]) -> FoodMacros {
        rows.filter { $0.day == day }.reduce(.zero) { sum, row in
            FoodMacros(kcal: sum.kcal + row.kcal, protein: sum.protein + row.protein,
                       carbs: sum.carbs + row.carbs, fat: sum.fat + row.fat, fiber: sum.fiber + row.fiber)
        }
    }

    static func logging(_ draft: FoodDraft, day: String, into rows: [FoodEntry]) -> [FoodEntry] {
        let name = clippedName(draft.name)
        guard !name.isEmpty else { return rows }
        let macros = sanitize(draft.macros)
        let entry = FoodEntry(id: UUID().uuidString, day: day, name: name,
                               kcal: macros.kcal, protein: macros.protein, carbs: macros.carbs,
                               fat: macros.fat, fiber: macros.fiber)
        return rows + [entry]
    }

    static func removing(_ id: String, from rows: [FoodEntry]) -> [FoodEntry] {
        rows.filter { $0.id != id }
    }

    static func remembering(_ draft: FoodDraft, code: String? = nil, frequent: Bool,
                            into templates: [FoodTemplate]) -> [FoodTemplate] {
        let name = clippedName(draft.name)
        guard !name.isEmpty else { return templates }
        let macros = sanitize(draft.macros)
        if let index = templates.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            var next = templates
            next[index].kcal = macros.kcal
            next[index].protein = macros.protein
            next[index].carbs = macros.carbs
            next[index].fat = macros.fat
            next[index].fiber = macros.fiber
            next[index].frequent = frequent || next[index].frequent
            if let code { next[index].code = code }
            return next
        }
        let template = FoodTemplate(id: UUID().uuidString, name: name, kcal: macros.kcal,
                                     protein: macros.protein, carbs: macros.carbs, fat: macros.fat,
                                     fiber: macros.fiber, frequent: frequent, code: code)
        return templates + [template]
    }

    static func togglingFrequent(_ id: String, in templates: [FoodTemplate]) -> [FoodTemplate] {
        templates.map { row in
            guard row.id == id else { return row }
            var copy = row
            copy.frequent.toggle()
            return copy
        }
    }

    static func frequent(_ templates: [FoodTemplate]) -> [FoodTemplate] {
        templates.filter(\.frequent)
    }

    static func matches(query: String, templates: [FoodTemplate]) -> [FoodTemplate] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let pool = templates + pantry
        guard !needle.isEmpty else { return frequent(templates) }
        return pool.filter { $0.name.range(of: needle, options: .caseInsensitive) != nil }
    }

    static func workoutKcal(_ rows: [WorkoutEnergy], day: String, calendar: Calendar = .current) -> Int {
        let sum = rows.reduce(0.0) { partial, row in
            guard PersonalDay.todayKey(Date(timeIntervalSince1970: TimeInterval(row.startTs)), calendar: calendar) == day,
                  let kcal = row.kcal, kcal > 0 else { return partial }
            return partial + kcal
        }
        return Int(sum.rounded())
    }

    static func fraction(_ value: Int, goal: Int) -> Double {
        guard goal > 0 else { return 0 }
        return min(1, Double(value) / Double(goal))
    }

    static func labelDraft(from text: String) -> FoodDraft? {
        let kcal = firstInt(text, patterns: ["calories\\D{0,12}(\\d+)", "energy\\D{0,12}(\\d+)\\s*kcal"])
        let protein = firstInt(text, patterns: ["protein\\D{0,8}(\\d+)"])
        let carbs = firstInt(text, patterns: ["carbohydrate\\D{0,8}(\\d+)", "carbs\\D{0,8}(\\d+)"])
        let fat = firstInt(text, patterns: ["total fat\\D{0,8}(\\d+)", "(?<!saturated )fat\\D{0,8}(\\d+)"])
        let fiber = firstInt(text, patterns: ["fiber\\D{0,8}(\\d+)", "fibre\\D{0,8}(\\d+)"])
        guard let kcal, protein != nil || carbs != nil || fat != nil else { return nil }
        let macros = sanitize(FoodMacros(kcal: kcal, protein: protein ?? 0, carbs: carbs ?? 0,
                                          fat: fat ?? 0, fiber: fiber ?? 0))
        return FoodDraft(name: "Packaged food", macros: macros, note: "Read from the label in the photo.")
    }

    static func pantryMatch(labels: [String]) -> FoodDraft? {
        let aliases: [(String, String)] = [
            ("cheeseburger", "Burger"), ("hamburger", "Burger"), ("burger", "Burger"),
            ("pizza", "Pizza slice"), ("banana", "Banana"), ("apple", "Apple"),
            ("avocado", "Avocado"), ("broccoli", "Broccoli"), ("salad", "Salad"),
            ("yogurt", "Greek yogurt"), ("oat", "Oats"), ("oatmeal", "Oats"),
            ("rice", "Rice"), ("pasta", "Pasta"), ("bagel", "Bagel"),
            ("bread", "Bread"), ("salmon", "Salmon"), ("tuna", "Tuna"),
            ("chicken", "Chicken breast"), ("egg", "Eggs"), ("coffee", "Coffee"),
            ("milk", "Milk"), ("potato", "Sweet potato"), ("peanut", "Peanut butter"),
        ]
        for label in labels {
            let folded = label.lowercased()
            if let hit = aliases.first(where: { folded.contains($0.0) }),
               let food = pantry.first(where: { $0.name == hit.1 }) {
                return FoodDraft(name: food.name,
                                  macros: FoodMacros(kcal: food.kcal, protein: food.protein, carbs: food.carbs,
                                                      fat: food.fat, fiber: food.fiber),
                                  note: "Estimated from the photo. Change anything that looks wrong.")
            }
        }
        return nil
    }

    static func digits(in code: String) -> String? {
        let digits = code.filter(\.isNumber)
        guard (8...14).contains(digits.count) else { return nil }
        return digits
    }

    static func draft(fromOpenFoodFacts data: Data) -> FoodDraft? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let product = json["product"] as? [String: Any] else { return nil }
        let name = (product["product_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty, let nutriments = product["nutriments"] as? [String: Any] else { return nil }
        let kcal = nutrient(nutriments, keys: ["energy-kcal_serving", "energy-kcal_100g", "energy-kcal"])
        guard let kcal else { return nil }
        let macros = sanitize(FoodMacros(
            kcal: kcal,
            protein: nutrient(nutriments, keys: ["proteins_serving", "proteins_100g", "proteins"]) ?? 0,
            carbs: nutrient(nutriments, keys: ["carbohydrates_serving", "carbohydrates_100g", "carbohydrates"]) ?? 0,
            fat: nutrient(nutriments, keys: ["fat_serving", "fat_100g", "fat"]) ?? 0,
            fiber: nutrient(nutriments, keys: ["fiber_serving", "fiber_100g", "fiber"]) ?? 0
        ))
        let ingredients = (product["ingredients_text"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return FoodDraft(name: clippedName(name), macros: macros, note: "From the product code.",
                          ingredients: String(ingredients.prefix(400)))
    }

    static func sanitize(_ macros: FoodMacros) -> FoodMacros {
        FoodMacros(kcal: clamp(macros.kcal, 0, 5000),
                   protein: clamp(macros.protein, 0, 400),
                   carbs: clamp(macros.carbs, 0, 500),
                   fat: clamp(macros.fat, 0, 300),
                   fiber: clamp(macros.fiber, 0, 150))
    }

    static func sanitizeGoals(_ goals: MealGoals) -> MealGoals {
        MealGoals(kcal: clamp(goals.kcal, 800, 8000),
                  protein: clamp(goals.protein, 0, 400),
                  carbs: clamp(goals.carbs, 0, 800),
                  fat: clamp(goals.fat, 0, 300),
                  fiber: clamp(goals.fiber, 0, 150))
    }

    static func clippedName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 80 { return trimmed }
        return String(trimmed.prefix(80))
    }

    private static func item(_ name: String, _ kcal: Int, _ protein: Int, _ carbs: Int, _ fat: Int, _ fiber: Int) -> FoodTemplate {
        FoodTemplate(id: "pantry-\(name)", name: name, kcal: kcal, protein: protein, carbs: carbs,
                     fat: fat, fiber: fiber, frequent: false, code: nil)
    }

    private static func clamp(_ value: Int, _ low: Int, _ high: Int) -> Int {
        min(high, max(low, value))
    }

    private static func firstInt(_ text: String, patterns: [String]) -> Int? {
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            guard let match = regex.firstMatch(in: text, options: [], range: range),
                  match.numberOfRanges > 1, let hit = Range(match.range(at: 1), in: text),
                  let value = Int(text[hit]) else { continue }
            return value
        }
        return nil
    }

    private static func nutrient(_ nutriments: [String: Any], keys: [String]) -> Int? {
        for key in keys {
            if let number = nutriments[key] as? Double, number >= 0 { return Int(number.rounded()) }
            if let number = nutriments[key] as? Int, number >= 0 { return number }
            if let text = nutriments[key] as? String, let number = Double(text) { return Int(number.rounded()) }
        }
        return nil
    }
}

enum GrokBotLink {
    static let idKey = "personal.grokBotId"

    static func savedID(_ defaults: UserDefaults = .standard) -> String? {
        let raw = defaults.string(forKey: idKey) ?? ""
        return botID(from: raw)
    }

    static func save(_ raw: String, defaults: UserDefaults = .standard) {
        if let id = botID(from: raw) {
            defaults.set(id, forKey: idKey)
        }
    }

    static func clear(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: idKey)
    }

    static func botID(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let url = URL(string: trimmed), let id = id(from: url) { return id }
        if let url = URL(string: "https://\(trimmed)"), trimmed.contains("/"), let id = id(from: url) { return id }
        return plainID(trimmed)
    }

    static func promptURL(id: String, text: String) -> URL? {
        guard let id = botID(from: id) else { return nil }
        let line = text.replacingOccurrences(of: "\n", with: " ")
        let clipped = String(line.prefix(1000))
        var parts = URLComponents()
        parts.scheme = "grokbot"
        parts.host = "app"
        parts.path = "/v1/prompt"
        parts.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "text", value: clipped),
        ]
        return parts.url
    }

    private static func id(from url: URL) -> String? {
        if let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
           let query = items.first(where: { $0.name == "id" })?.value,
           let id = plainID(query) {
            return id
        }
        let parts = url.path.split(separator: "/").map(String.init)
        if let bot = parts.last, parts.dropLast().last?.caseInsensitiveCompare("bot") == .orderedSame,
           let id = plainID(bot) {
            return id
        }
        return nil
    }

    private static func plainID(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (4...80).contains(trimmed.count) else { return nil }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return trimmed
    }
}
