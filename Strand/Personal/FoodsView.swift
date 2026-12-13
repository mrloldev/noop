import SwiftUI
import StrandDesign
#if canImport(PhotosUI)
import PhotosUI
#endif
#if canImport(UIKit)
import UIKit
#endif

struct FoodsView: View {
    @AppStorage(FoodLog.entriesKey) private var entriesRaw = ""
    @AppStorage(FoodLog.templatesKey) private var templatesRaw = ""
    @AppStorage(FoodLog.goalsKey) private var goalsRaw = ""
    @Environment(\.colorScheme) private var scheme

    @State private var selected = Date()
    @State private var draft: FoodDraft?
    @State private var showAdd = false
    @State private var showName = false
    @State private var showCode = false
    @State private var showGoals = false
    @State private var showCamera = false
    @State private var reading = false
    @State private var status = ""
    #if canImport(PhotosUI)
    @State private var photoItem: PhotosPickerItem?
    #endif
    #if canImport(UIKit)
    @State private var cameraImage: UIImage?
    #endif

    private var day: String { PersonalDay.todayKey(selected) }
    private var entries: [FoodEntry] { FoodLog.decodeEntries(entriesRaw) }
    private var templates: [FoodTemplate] { FoodLog.decodeTemplates(templatesRaw) }
    private var goals: MealGoals { FoodLog.decodeGoals(goalsRaw) }
    private var logged: [FoodEntry] { entries.filter { $0.day == day } }
    private var eaten: FoodMacros { FoodLog.totals(on: day, in: entries) }
    private var caloriesLeft: Int { max(0, goals.kcal - eaten.kcal) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                weekStrip
                    .padding(.top, 8)
                ringsCard
                    .padding(.top, 24)
                if reading { ProgressView("Reading the meal").padding(.top, 16) }
                if !status.isEmpty {
                    Text(status)
                        .font(.system(size: 15))
                        .foregroundStyle(NoopInk.secondary)
                        .padding(.top, 12)
                }
                meals
                    .padding(.top, 32)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(NoopInk.canvas(scheme).ignoresSafeArea())
        .navigationTitle("Foods")
        .safeAreaInset(edge: .bottom, spacing: 0) {
            NoopPrimaryButton(title: "Add food") { showAdd = true }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(NoopInk.canvas(scheme))
        }
        .sheet(isPresented: $showAdd) {
            addSheet
        }
        .sheet(item: $draft) { item in
            FoodDraftSheet(draft: item, onSave: save)
                .noopSheetCanvas()
        }
        .sheet(isPresented: $showName) {
            FoodNameSheet(templates: templates) { picked in
                showName = false
                draft = picked
            }
            .noopSheetCanvas()
        }
        .sheet(isPresented: $showCode) {
            FoodCodeSheet { found in
                showCode = false
                if let found {
                draft = found
                status = ""
            } else {
                status = "No match for that code. Add it by name."
            }
            }
            .noopSheetCanvas()
        }
        .sheet(isPresented: $showGoals) {
            MealGoalsSheet(goals: goals) { next in
                goalsRaw = FoodLog.encodeGoals(next)
                showGoals = false
            }
            .noopSheetCanvas()
        }
        #if canImport(UIKit)
        .sheet(isPresented: $showCamera) {
            MealCamera(image: $cameraImage).ignoresSafeArea()
        }
        .onChangeCompat(of: cameraImage) { image in
            guard let image else { return }
            cameraImage = nil
            Task { await read(image) }
        }
        #endif
        #if canImport(PhotosUI)
        .onChangeCompat(of: photoItem) { item in
            guard let item else { return }
            Task { await readLibrary(item) }
        }
        #endif
    }

    private var weekStrip: some View {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .weekOfYear, for: selected)?.start ?? selected
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        return NoopWeekStrip(days: days, selected: selected, hasData: { date in
            entries.contains { $0.day == PersonalDay.todayKey(date) }
        }, onSelect: { selected = $0 })
    }

    private var ringsCard: some View {
        let over = goals.kcal > 0 && eaten.kcal > goals.kcal
        return InkCard {
            VStack(spacing: 16) {
                Button { showGoals = true } label: {
                    NoopRing(progress: goals.kcal > 0 ? Double(eaten.kcal) / Double(goals.kcal) : nil,
                             size: 200, stroke: 14,
                             center: NoopFormat.grouped(over ? eaten.kcal - goals.kcal : caloriesLeft),
                             caption: over ? "over" : "left",
                             label: "")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(over ? "\(eaten.kcal - goals.kcal) calories over" : "\(caloriesLeft) calories left")
                HStack(alignment: .top, spacing: 8) {
                    macroRing("Protein", eaten: eaten.protein, goal: goals.protein)
                    macroRing("Carbs", eaten: eaten.carbs, goal: goals.carbs)
                    macroRing("Fat", eaten: eaten.fat, goal: goals.fat)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func macroRing(_ title: String, eaten: Int, goal: Int) -> some View {
        let left = max(0, goal - eaten)
        return NoopRing(progress: goal > 0 ? Double(eaten) / Double(goal) : nil,
                        size: 64, stroke: 6,
                        center: "\(left)g",
                        label: title)
    }

    private var waiting: [FoodTemplate] {
        let loggedNames = Set(logged.map { $0.name.lowercased() })
        return FoodLog.frequent(templates).filter { !loggedNames.contains($0.name.lowercased()) }
    }

    private var frequentRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Not logged")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
            if waiting.isEmpty {
                Text("Nothing waiting.")
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .padding(.vertical, 8)
            } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(waiting) { food in
                        Button {
                            draft = FoodDraft(name: food.name,
                                               macros: FoodMacros(kcal: food.kcal, protein: food.protein,
                                                                   carbs: food.carbs, fat: food.fat, fiber: food.fiber),
                                               note: "A meal you marked frequent.")
                        } label: {
                            Text(food.name)
                                .font(StrandFont.footnote.weight(.semibold))
                                .foregroundStyle(StrandPalette.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(StrandPalette.textPrimary.opacity(0.22), lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            }
        }
    }

    private var logButtons: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add food")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(NoopInk.foreground)
            #if canImport(UIKit)
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    showAdd = false
                    showCamera = true
                } label: {
                    Text("Photo")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(NoopInk.onForeground(scheme))
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(NoopInk.foreground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            #endif
            HStack(spacing: 12) {
                Button {
                    showAdd = false
                    showCode = true
                } label: { outlineChoice("Barcode") }
                .buttonStyle(.plain)
                Button {
                    showAdd = false
                    showName = true
                } label: { outlineChoice("Search") }
                .buttonStyle(.plain)
            }
            #if canImport(PhotosUI)
            PhotosPicker(selection: $photoItem, matching: .images) {
                outlineChoice("Library")
            }
            .buttonStyle(.plain)
            #endif
            if !waiting.isEmpty {
                NoopSectionHeader(title: "Frequent")
                    .padding(.top, 12)
                NoopGroup {
                    ForEach(Array(waiting.prefix(8).enumerated()), id: \.element.id) { index, food in
                        if index > 0 { NoopHairline() }
                        Button {
                            showAdd = false
                            draft = FoodDraft(name: food.name,
                                               macros: FoodMacros(kcal: food.kcal, protein: food.protein,
                                                                   carbs: food.carbs, fat: food.fat, fiber: food.fiber),
                                               note: "A meal you marked frequent.")
                        } label: {
                            HStack {
                                Text(food.name)
                                    .font(.system(size: 17))
                                    .foregroundStyle(NoopInk.foreground)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "plus")
                                    .foregroundStyle(NoopInk.foreground)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 52)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Button { showAdd = false; showGoals = true } label: {
                NoopNavRow(symbol: "target", title: "Meal goals", value: "\(goals.kcal)")
            }
            .buttonStyle(.plain)
        }
    }

    private func outlineChoice(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(NoopInk.foreground)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(NoopInk.border(scheme), lineWidth: 1)
            )
    }

    private func addChoice(_ title: LocalizedStringKey, systemImage: String) -> some View {
        NoopSmallCard {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(StrandFont.title2)
                    .frame(width: 28)
                    .foregroundStyle(StrandPalette.textPrimary)
                Text(title)
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textPrimary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(StrandFont.footnote.weight(.semibold))
                    .foregroundStyle(StrandPalette.textSecondary)
            }
        }
    }

    private var addSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            logButtons
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NoopInk.canvas(scheme).ignoresSafeArea())
        .noopSheetPresentation(largeFirst: false)
    }

    private var meals: some View {
        VStack(alignment: .leading, spacing: 0) {
            NoopSectionHeader(title: "Logged")
            if logged.isEmpty {
                NoopEmptyState(symbol: "fork.knife", title: "Nothing logged today")
            } else {
                NoopGroup {
                    ForEach(Array(logged.enumerated()), id: \.element.id) { index, meal in
                        if index > 0 { NoopHairline() }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(meal.name)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(NoopInk.foreground)
                                .lineLimit(1)
                            Text("\(meal.kcal) kcal · \(meal.protein)g protein · \(meal.carbs)g carbs · \(meal.fat)g fat")
                                .font(.system(size: 15))
                                .foregroundStyle(NoopInk.secondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(minHeight: 60)
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button("Mark frequent") { markFrequent(meal) }
                            Button("Remove", role: .destructive) {
                                entriesRaw = FoodLog.encodeEntries(FoodLog.removing(meal.id, from: entries))
                            }
                        }
                    }
                }
            }
        }
    }

    private func markFrequent(_ meal: FoodEntry) {
        let item = FoodDraft(name: meal.name,
                              macros: FoodMacros(kcal: meal.kcal, protein: meal.protein,
                                                  carbs: meal.carbs, fat: meal.fat, fiber: meal.fiber),
                              note: "")
        if let existing = templates.first(where: { $0.name.caseInsensitiveCompare(meal.name) == .orderedSame }) {
            templatesRaw = FoodLog.encodeTemplates(FoodLog.togglingFrequent(existing.id, in: templates))
        } else {
            templatesRaw = FoodLog.encodeTemplates(FoodLog.remembering(item, frequent: true, into: templates))
        }
    }

    private func save(_ item: FoodDraft, frequent: Bool) {
        entriesRaw = FoodLog.encodeEntries(FoodLog.logging(item, day: day, into: entries))
        templatesRaw = FoodLog.encodeTemplates(FoodLog.remembering(item, frequent: frequent, into: templates))
        draft = nil
        status = ""
    }

    #if canImport(UIKit)
    private func read(_ image: UIImage) async {
        showAdd = false
        reading = true
        let found = await FoodPhotoRead.draft(from: image)
        reading = false
        draft = found
    }
    #endif

    #if canImport(PhotosUI)
    private func readLibrary(_ item: PhotosPickerItem) async {
        reading = true
        #if canImport(UIKit)
        showAdd = false
        if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
            let found = await FoodPhotoRead.draft(from: image)
            reading = false
            photoItem = nil
            draft = found
            return
        }
        #endif
        reading = false
        photoItem = nil
        status = "That photo could not be read."
    }
    #endif
}

private struct FoodDraftSheet: View {
    @State private var draft: FoodDraft
    @State private var base: FoodMacros
    @State private var servings = 1
    @State private var frequent = false
    var onSave: (FoodDraft, Bool) -> Void

    init(draft: FoodDraft, onSave: @escaping (FoodDraft, Bool) -> Void) {
        _draft = State(initialValue: draft)
        _base = State(initialValue: draft.macros)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TextField("Food name", text: $draft.name)
                        .font(StrandFont.title2)
                        .foregroundStyle(StrandPalette.textPrimary)
                    if !draft.note.isEmpty {
                        Text(draft.note)
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Stepper(value: $servings, in: 1...12) {
                        Text("Servings \(servings)")
                            .font(StrandFont.body)
                            .foregroundStyle(StrandPalette.textPrimary)
                    }
                    .tint(StrandPalette.textPrimary)
                    .onChangeCompat(of: servings) { applyServings($0) }
                    Text("\(draft.macros.kcal)")
                        .font(StrandFont.number(64))
                        .foregroundStyle(StrandPalette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Calories")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                    Stepper(value: calorieBinding, in: 0...5000, step: 10) {
                        Text("Correct calories")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                    }
                    .tint(StrandPalette.textPrimary)
                    HStack(alignment: .top, spacing: 12) {
                        macroStepper("Protein", \.protein)
                        macroStepper("Carbs", \.carbs)
                        macroStepper("Fat", \.fat)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Ingredients")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                        TextField("What is in it", text: $draft.ingredients, axis: .vertical)
                            .font(StrandFont.body)
                            .lineLimit(3...6)
                    }
                    Toggle("Mark frequent", isOn: $frequent)
                        .font(StrandFont.body)
                        .tint(StrandPalette.textPrimary)
                    InkButton(title: "Done") { onSave(draft, frequent) }
                        .disabled(FoodLog.clippedName(draft.name).isEmpty)
                        .accessibilityLabel("Done")
                }
                .padding(20)
            }
            .background(FoodsCanvas())
        }
        .noopSheetPresentation(largeFirst: true)
    }

    private var calorieBinding: Binding<Int> {
        Binding(get: { draft.macros.kcal }, set: { correct(\.kcal, to: $0) })
    }

    private func macroStepper(_ title: String, _ key: WritableKeyPath<FoodMacros, Int>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(draft.macros[keyPath: key])g")
                .font(StrandFont.number(22))
                .foregroundStyle(StrandPalette.textPrimary)
            Text(title)
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
            Stepper(title, value: Binding(get: { draft.macros[keyPath: key] },
                                          set: { correct(key, to: $0) }), in: 0...500)
                .labelsHidden()
                .tint(StrandPalette.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func applyServings(_ count: Int) {
        let next = max(1, count)
        draft.macros = FoodLog.sanitize(FoodMacros(
            kcal: base.kcal * next,
            protein: base.protein * next,
            carbs: base.carbs * next,
            fat: base.fat * next,
            fiber: base.fiber * next))
    }

    private func correct(_ key: WritableKeyPath<FoodMacros, Int>, to value: Int) {
        let per = Int((Double(value) / Double(max(servings, 1))).rounded())
        base[keyPath: key] = per
        draft.macros[keyPath: key] = value
    }
}

private struct FoodNameSheet: View {
    let templates: [FoodTemplate]
    var onPick: (FoodDraft) -> Void
    @State private var query = ""
    @State private var selected: FoodTemplate?
    @FocusState private var focused: Bool

    private var name: String { FoodLog.clippedName(query) }
    private var results: [FoodTemplate] { FoodLog.matches(query: query, templates: templates) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Food name", text: $query)
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(StrandPalette.textPrimary.opacity(0.35), lineWidth: 1)
                )
                .focused($focused)
                .accessibilityLabel("Food name")
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(results) { food in
                        let on = selected?.id == food.id
                        Button {
                            selected = food
                            query = food.name
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(food.name)
                                    .font(on ? StrandFont.body.weight(.semibold) : StrandFont.body)
                                    .foregroundStyle(StrandPalette.textPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text("\(food.kcal)")
                                    .font(StrandFont.footnote)
                                    .foregroundStyle(StrandPalette.textSecondary)
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(StrandPalette.textPrimary.opacity(on ? 0.9 : 0.2), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(food.name), \(food.kcal) calories")
                    }
                }
            }
            Button(action: commit) {
                Text("Done")
                    .font(StrandFont.headline.weight(.semibold))
                    .foregroundStyle(StrandPalette.surfaceBase)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(StrandPalette.textPrimary,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(name.isEmpty)
            .accessibilityLabel("Done")
        }
        .padding(20)
        .background(FoodsCanvas().ignoresSafeArea())
        .onAppear { focused = true }
        .onChangeCompat(of: query) { text in
            if selected?.name.caseInsensitiveCompare(text) != .orderedSame { selected = nil }
        }
        .noopSheetPresentation(largeFirst: true)
    }

    private func commit() {
        guard !name.isEmpty else { return }
        if let selected, selected.name.caseInsensitiveCompare(name) == .orderedSame {
            onPick(FoodDraft(name: selected.name,
                             macros: FoodMacros(kcal: selected.kcal, protein: selected.protein,
                                                 carbs: selected.carbs, fat: selected.fat, fiber: selected.fiber),
                             note: "From your list. Change the serving if you need to."))
        } else {
            onPick(FoodDraft(name: name, macros: .zero, note: "Add the numbers you know."))
        }
    }
}

private struct FoodCodeSheet: View {
    var onFinish: (FoodDraft?) -> Void
    @State private var manual = ""
    @State private var looking = false
    #if canImport(UIKit)
    @State private var scanning = true
    #endif

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("A product barcode is looked up once. A QR code with a name is used as the name. The photo of a meal never leaves this phone.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .padding(.horizontal, 16)
                #if canImport(UIKit)
                if scanning && UIImagePickerController.isSourceTypeAvailable(.camera) {
                    ProductCodeScanner { code in
                        scanning = false
                        Task { await lookup(code) }
                    }
                    .frame(height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 16)
                }
                #endif
                TextField("Type a code", text: $manual)
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(StrandPalette.textPrimary.opacity(0.35), lineWidth: 1)
                    )
                    .padding(.horizontal, 16)
                    .accessibilityLabel("Barcode")
                InkButton(title: looking ? "Looking up" : "Look up") { Task { await lookup(manual) } }
                    .disabled(looking || manual.trimmingCharacters(in: .whitespaces).isEmpty)
                    .padding(.horizontal, 16)
                    .accessibilityLabel("Look up the barcode")
                Spacer()
            }
            .padding(.top, 16)
            .background(FoodsCanvas())
            .navigationTitle("Barcode")
            .foodInlineTitle()
        }
        .noopSheetPresentation(largeFirst: true)
    }

    private func lookup(_ raw: String) async {
        looking = true
        let found = await FoodCodeLookup.draft(for: raw)
        looking = false
        onFinish(found)
    }
}

struct MealGoalsSheet: View {
    @State var goals: MealGoals
    var onSave: (MealGoals) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Meal goals")
                .font(StrandFont.title2)
                .foregroundStyle(StrandPalette.textPrimary)
            goalRow("Calories", value: $goals.kcal, range: 800...8000, step: 50, suffix: "")
            goalRow("Protein", value: $goals.protein, range: 0...400, step: 5, suffix: "g")
            goalRow("Carbs", value: $goals.carbs, range: 0...800, step: 5, suffix: "g")
            goalRow("Fat", value: $goals.fat, range: 0...300, step: 5, suffix: "g")
            goalRow("Fiber", value: $goals.fiber, range: 0...150, step: 5, suffix: "g")
            Spacer(minLength: 0)
            InkButton(title: "Save") { onSave(goals) }
                .accessibilityLabel("Save meal goals")
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FoodsCanvas().ignoresSafeArea())
        .noopSheetPresentation(largeFirst: false)
    }

    private func goalRow(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int, suffix: String) -> some View {
        Stepper(value: value, in: range, step: step) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                Text(suffix.isEmpty ? "\(value.wrappedValue)" : "\(value.wrappedValue) \(suffix)")
                    .font(StrandFont.number(28))
                    .foregroundStyle(StrandPalette.textPrimary)
            }
        }
        .tint(StrandPalette.textPrimary)
    }
}

private struct InkButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        NoopPrimaryButton(title: title, action: action)
    }
}

private struct FoodsCanvas: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View { NoopInk.canvas(scheme) }
}

private extension View {
    @ViewBuilder
    func foodInlineTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}
