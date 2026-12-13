import SwiftUI
import StrandDesign

// Today's actions, in one card: steps, sleep, and food. A tap on sleep opens the
// sleep screen. A tap on food opens Foods. Weight is asked only every two days.

struct PersonalTodayCard: View {
    let steps: Int?
    let sleepMinutes: Int?
    var workoutKcal: Int = 0
    /// Heart-rate day score, 0–100. Session efforts are combined with it in the ring.
    var strain: Double? = nil
    var sessionStrains: [Double] = []
    var recovery: Double? = nil
    /// Whole-day calories burned, when the day has a real figure.
    var caloriesOut: Double? = nil
    var day: String = PersonalDay.todayKey()
    var showsTodayActions: Bool = true

    private let ring: CGFloat = 96
    private let ringLine: CGFloat = 8

    @AppStorage(PersonalDay.stepGoalKey) private var stepGoal = PersonalDay.defaultStepGoal
    @AppStorage(FoodLog.entriesKey) private var foodRaw = ""
    @AppStorage(FoodLog.goalsKey) private var goalsRaw = ""
    @AppStorage(PersonalDay.weightTickKey) private var weightTick = 0
    @EnvironmentObject private var router: NavRouter

    @State private var weights: [PersonalDay.WeightEntry] = []
    @State private var snoozedThrough = ""
    @State private var editingGoal = false
    @State private var showWeight = false

    private var verdict: PersonalDay.StepVerdict { PersonalDay.stepVerdict(steps: steps, goal: stepGoal) }
    private var eaten: FoodMacros { FoodLog.totals(on: day, in: FoodLog.decodeEntries(foodRaw)) }
    private var mealGoals: MealGoals { FoodLog.decodeGoals(goalsRaw) }
    private var weightDue: Bool {
        PersonalDay.weightAskIsDue(lastDay: PersonalDay.latestWeight(weights)?.day,
                                   today: PersonalDay.todayKey(),
                                   snoozedThrough: snoozedThrough)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            progressRings
            if editingGoal {
                Stepper(value: $stepGoal, in: 1_000...40_000, step: 500) {
                    Text("Step goal \(grouped(stepGoal))")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                .accessibilityLabel("Daily step objective")
            }
            if showsTodayActions {
                weightControl
                WakeAlarmControl()
            }
        }
        .sheet(isPresented: $showWeight) {
            WeightLogSheet { showWeight = false }
        }
        .onAppear {
            reloadWeight()
            FitnessLive.note(steps: steps, sleep: sleepMinutes)
        }
        .onChangeCompat(of: weightTick) { _ in reloadWeight() }
        .onChangeCompat(of: steps) { FitnessLive.note(steps: $0, sleep: sleepMinutes) }
        .onChangeCompat(of: sleepMinutes) { FitnessLive.note(steps: steps, sleep: $0) }
    }

    private var stepsLeftLine: String {
        if verdict == .done { return "Done" }
        let left = max(stepGoal - (steps ?? 0), 0)
        return "\(grouped(left)) to go"
    }

    private var burned: Double? {
        if let caloriesOut { return caloriesOut }
        return workoutKcal > 0 ? Double(workoutKcal) : nil
    }

    private var progressRings: some View {
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 8) {
                NavigationLink(value: TabRoute.sleep) {
                    NoopCircleChart(title: "Sleep",
                                    value: sleepMinutes.map(Double.init),
                                    fraction: Double(sleepMinutes ?? 0) / 480,
                                    diameter: ring,
                                    lineWidth: ringLine,
                                    format: { value in
                                        let minutes = Int(value.rounded())
                                        return "\(minutes / 60)h"
                                    })
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens sleep")
                Button { editingGoal.toggle() } label: {
                    VStack(spacing: 4) {
                        if let steps {
                            GlowRing(fraction: stepGoal > 0 ? Double(steps) / Double(stepGoal) : 0,
                                     value: Double(steps),
                                     format: { grouped(Int($0.rounded())) },
                                     color: StrandPalette.textPrimary,
                                     diameter: ring,
                                     lineWidth: ringLine)
                        } else {
                            Text("—")
                                .font(GlowRing.centerFont(diameter: ring))
                                .frame(width: ring, height: ring)
                        }
                        Text(stepsLeftLine)
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("Steps")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(verdict == .done ? "Steps done" : "Steps not done")
                HowHardRing(dayScore: strain,
                            sessions: sessionStrains,
                            includeLive: showsTodayActions,
                            diameter: ring,
                            lineWidth: ringLine)
            }
            HStack(alignment: .top, spacing: 8) {
                NavigationLink(value: TabRoute.metric(HeroRingMetric.charge)) {
                    NoopCircleChart(title: "Recovery",
                                    value: recovery,
                                    fraction: (recovery ?? 0) / 100,
                                    diameter: ring,
                                    lineWidth: ringLine,
                                    format: { "\(Int($0.rounded()))" })
                }
                .buttonStyle(.plain)
                Button { router.requestFoods() } label: {
                    NoopCircleChart(title: "Calories in",
                                    value: Double(eaten.kcal),
                                    fraction: mealGoals.kcal > 0 ? Double(eaten.kcal) / Double(mealGoals.kcal) : 0,
                                    diameter: ring,
                                    lineWidth: ringLine,
                                    format: { "\(Int($0.rounded()))" })
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens foods")
                NavigationLink(value: TabRoute.workouts) {
                    NoopCircleChart(title: "Calories out",
                                    value: burned,
                                    fraction: (burned ?? 0) / 800,
                                    diameter: ring,
                                    lineWidth: ringLine,
                                    format: { "\(Int($0.rounded()))" })
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var weightControl: some View {
        HStack(spacing: 12) {
            Button("Log weight") { showWeight = true }
                .buttonStyle(.plain)
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
            Spacer(minLength: 8)
            if weightDue {
                Button("Not today", action: snoozeWeight)
                    .buttonStyle(.plain)
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
            }
        }
    }

    private func reloadWeight() {
        let defaults = UserDefaults.standard
        weights = PersonalDay.decodeWeights(defaults.data(forKey: PersonalDay.weightLogKey))
        snoozedThrough = defaults.string(forKey: PersonalDay.weightSnoozeKey) ?? ""
    }

    private func snoozeWeight() {
        UserDefaults.standard.set(PersonalDay.todayKey(), forKey: PersonalDay.weightSnoozeKey)
        snoozedThrough = PersonalDay.todayKey()
        weightTick += 1
    }

    private func grouped(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = AppLanguage.activeLocale
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}

private struct HowHardRing: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(UnitPrefs.effortScaleKey) private var effortScaleRaw = EffortScale.hundred.rawValue
    let dayScore: Double?
    let sessions: [Double]
    let includeLive: Bool
    let diameter: CGFloat
    let lineWidth: CGFloat

    private var effortScale: EffortScale { UnitPrefs.resolveEffortScale(effortScaleRaw) }
    private var shown: Double? {
        let live = includeLive ? (model.activeWorkout?.liveStrain ?? 0) : 0
        let extra = live > 0 ? [live] : []
        return PersonalDay.dayEffort(day: dayScore, sessions: sessions + extra)
            .map { UnitFormatter.effortValue($0, scale: effortScale) }
    }
    private var maxValue: Double { effortScale == .whoop ? 21 : 100 }

    var body: some View {
        NavigationLink(value: TabRoute.workouts) {
            NoopCircleChart(title: "How hard",
                            value: shown,
                            fraction: shown.map { min(1, max(0, $0 / maxValue)) } ?? 0,
                            diameter: diameter,
                            lineWidth: lineWidth,
                            format: { value in
                                effortScale == .whoop
                                    ? String(format: "%.1f", value)
                                    : "\(Int(value.rounded()))"
                            })
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens workouts")
    }
}

struct WeightLogSheet: View {
    var onDone: () -> Void
    @EnvironmentObject private var profile: ProfileStore
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(PersonalDay.weightTickKey) private var weightTick = 0
    @State private var choice = 700

    private var imperial: Bool { (UnitSystem(rawValue: unitSystemRaw) ?? .metric) == .imperial }
    private var choices: [Int] {
        imperial ? Array(stride(from: 80, through: 400, by: 1)) : Array(stride(from: 300, through: 2_000, by: 5))
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text(imperial ? "Pounds" : "Kilograms")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                Picker("Weight", selection: $choice) {
                    ForEach(choices, id: \.self) { item in
                        Text(label(item)).tag(item)
                    }
                }
                .pickerStyle(.wheel)
                .labelsHidden()
                Button("Save", action: save)
                    .buttonStyle(NoopButtonStyle(.primary, fullWidth: true))
                    .disabled(kilograms(from: choice) == nil)
            }
            .padding(20)
            .background(StrandPalette.surfaceBase)
            .navigationTitle("Weight")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", action: onDone) } }
        }
        .onAppear { choice = nearestChoice }
        .noopSheetPresentation(largeFirst: false)
    }

    private func label(_ item: Int) -> String {
        if imperial { return "\(item) lb" }
        return String(format: "%.1f kg", locale: Locale(identifier: "en_US_POSIX"), Double(item) / 10)
    }

    private var nearestChoice: Int {
        let target = imperial ? Int((profile.weightKg * 2.20462).rounded()) : Int((profile.weightKg * 10).rounded())
        return choices.min { abs($0 - target) < abs($1 - target) } ?? choices[choices.count / 2]
    }

    private func kilograms(from item: Int) -> Double? {
        let text = imperial ? String(item) : String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), Double(item) / 10)
        return PersonalDay.kilograms(fromEntered: text, imperial: imperial)
    }

    private func save() {
        guard let kg = kilograms(from: choice) else { return }
        let defaults = UserDefaults.standard
        let rows = PersonalDay.decodeWeights(defaults.data(forKey: PersonalDay.weightLogKey))
        defaults.set(PersonalDay.encodeWeights(PersonalDay.recordingWeight(kg, day: PersonalDay.todayKey(), into: rows)),
                     forKey: PersonalDay.weightLogKey)
        defaults.removeObject(forKey: PersonalDay.weightSnoozeKey)
        profile.weightKg = kg
        weightTick += 1
        onDone()
    }
}

struct WakeAlarmControl: View {
    @EnvironmentObject private var behavior: BehaviorStore
    @EnvironmentObject private var model: AppModel
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text("Alarm")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                    Spacer(minLength: 8)
                    Text(timeLabel)
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Alarm \(timeLabel)")
            .accessibilityHint(expanded ? "Hides alarm details" : "Shows alarm details")
            if expanded {
                DatePicker("Time", selection: alarmTime, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .accessibilityLabel("Alarm time")
                Toggle("On", isOn: $behavior.smartAlarmEnabled)
                    .font(StrandFont.footnote)
                    .tint(StrandPalette.textPrimary)
                Button("Dismiss") { model.dismissWakeBuzz() }
                    .buttonStyle(.plain)
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .accessibilityLabel("Dismiss the wake-up buzz")
            }
        }
        .padding(.vertical, 4)
        .onChangeCompat(of: behavior.smartAlarmEnabled) { _ in model.applySmartAlarm() }
        .onChangeCompat(of: behavior.smartAlarmMinutes) { _ in model.applySmartAlarm() }
    }

    private var timeLabel: String {
        let hour = behavior.smartAlarmMinutes / 60
        let minute = behavior.smartAlarmMinutes % 60
        var parts = DateComponents()
        parts.hour = hour
        parts.minute = minute
        let date = Calendar.current.date(from: parts) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    private var alarmTime: Binding<Date> {
        Binding(
            get: {
                var c = DateComponents()
                c.hour = behavior.smartAlarmMinutes / 60
                c.minute = behavior.smartAlarmMinutes % 60
                return Calendar.current.date(from: c) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                behavior.smartAlarmMinutes = (c.hour ?? 7) * 60 + (c.minute ?? 0)
            }
        )
    }
}
