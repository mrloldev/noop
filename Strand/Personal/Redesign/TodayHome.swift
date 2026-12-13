import SwiftUI
import StrandDesign
import WhoopStore

/// Today, rebuilt to the redesign spec: week strip, six rings, log rows, activities.
struct TodayHome: View {
    @EnvironmentObject private var router: NavRouter
    @EnvironmentObject private var repo: Repository
    @EnvironmentObject private var profile: ProfileStore
    @Environment(\.colorScheme) private var scheme

    let selectedDate: Date
    let isToday: Bool
    let sleepMinutes: Int?
    let steps: Int?
    let stepGoal: Int
    let howHard: Double?
    let recovery: Double?
    let caloriesIn: Int
    let calorieGoal: Int
    let caloriesOut: Double?
    let activities: [TodayActivity]
    let hasData: (Date) -> Bool
    let onSelect: (Date) -> Void

    @State private var showWeight = false
    @State private var metric: TodayMetric?
    @State private var showSleepAdd = false
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue

    private var weekDays: [Date] {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NoopWeekStrip(days: weekDays, selected: selectedDate, hasData: hasData, onSelect: onSelect)
                .padding(.top, 16)
            ringsCard
                .padding(.top, 24)
            if isToday {
                NoopSectionHeader(title: "Log")
                    .padding(.top, 32)
                logGroup
            }
            NoopSectionHeader(title: "Activities", actionTitle: "See all") { router.openTrends() }
                .padding(.top, 32)
            activityGroup
        }
        .sheet(isPresented: $showWeight) { WeightLogSheet(onDone: { showWeight = false }) }
        .sheet(item: $metric) { item in
            TodayMetricSheet(metric: item)
        }
        .sheet(isPresented: $showSleepAdd) { ManualSleepSheet() }
    }

    private var ringsCard: some View {
        InkCard {
            VStack(spacing: 20) {
                HStack(alignment: .top, spacing: 12) {
                    NavigationLink { SleepNightScreen() } label: { sleepRing }
                        .buttonStyle(.plain)
                    Button { metric = .steps } label: { stepsRing }.buttonStyle(.plain)
                    Button { metric = .effort } label: { effortRing }.buttonStyle(.plain)
                }
                HStack(alignment: .top, spacing: 12) {
                    Button { metric = .recovery } label: { recoveryRing }.buttonStyle(.plain)
                    Button { router.requestFoods() } label: { caloriesInRing }.buttonStyle(.plain)
                    Button { metric = .caloriesOut } label: { caloriesOutRing }.buttonStyle(.plain)
                }
                NoopHairline()
                stepsToGo
            }
        }
    }

    private var sleepRing: some View {
        NoopRing(progress: sleepMinutes.map { min(1.5, Double($0) / 480) },
                 center: sleepMinutes.map(NoopFormat.sleepClock) ?? "–",
                 label: "Sleep")
    }

    private var stepsRing: some View {
        let over = (steps ?? 0) > stepGoal && stepGoal > 0
        let center: String = {
            guard let steps else { return "–" }
            let text = NoopFormat.compactCount(steps)
            return over ? text + "+" : text
        }()
        return NoopRing(progress: steps.map { stepGoal > 0 ? Double($0) / Double(stepGoal) : 0 },
                        center: center, label: "Steps")
    }

    private var effortRing: some View {
        NoopRing(progress: howHard.map { $0 / 21 },
                 center: howHard.map { String(format: "%.1f", $0) } ?? "–",
                 label: "How hard")
    }

    private var recoveryRing: some View {
        NoopRing(progress: recovery.map { $0 / 100 },
                 center: recovery.map { "\(Int($0.rounded()))%" } ?? "–",
                 label: "Recovery")
    }

    private var caloriesInRing: some View {
        let over = calorieGoal > 0 && caloriesIn > calorieGoal
        return NoopRing(progress: calorieGoal > 0 ? Double(caloriesIn) / Double(calorieGoal) : nil,
                        center: NoopFormat.grouped(caloriesIn),
                        caption: over ? "over" : nil,
                        label: "Calories in")
    }

    private var caloriesOutRing: some View {
        let goal = 800.0
        return NoopRing(progress: caloriesOut.map { $0 / goal },
                        center: caloriesOut.map { NoopFormat.grouped(Int($0.rounded())) } ?? "–",
                        label: "Calories out")
    }

    private var stepsToGo: some View {
        let done = (steps ?? 0) >= stepGoal && stepGoal > 0 && steps != nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(NoopInk.foreground)
                    Text("Goal reached · \(NoopFormat.grouped(steps ?? 0))")
                        .font(.system(size: 17, weight: .semibold))
                } else {
                    Text(steps == nil ? "Steps" : "\(NoopFormat.grouped(max(stepGoal - (steps ?? 0), 0))) steps to go")
                        .font(.system(size: 17, weight: .semibold))
                    Spacer()
                    Text("of \(NoopFormat.grouped(stepGoal))")
                        .font(.system(size: 15))
                        .foregroundStyle(NoopInk.secondary)
                }
            }
            .foregroundStyle(NoopInk.foreground)
            GeometryReader { geo in
                let fraction = stepGoal > 0 ? min(1, Double(steps ?? 0) / Double(stepGoal)) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(NoopInk.track(scheme))
                    Capsule().fill(NoopInk.foreground).frame(width: geo.size.width * fraction)
                }
            }
            .frame(height: 4)
        }
    }

    private var logGroup: some View {
        NoopGroup {
            Button { showWeight = true } label: {
                NoopNavRow(symbol: "scalemass", title: "Weight",
                           value: weightValue, caption: weightCaption)
            }
            .buttonStyle(.plain)
            NoopHairline().padding(.leading, 16)
            WakeAlarmControl()
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
        }
    }

    private var weightValue: String? {
        let kg = profile.weightKg
        guard kg > 0 else { return nil }
        let imperial = (UnitSystem(rawValue: unitSystemRaw) ?? .metric) == .imperial
        return imperial
            ? "\(Int((kg * 2.20462).rounded())) lb"
            : String(format: "%.1f kg", kg)
    }

    private var weightCaption: String? { isToday ? "Today" : nil }

    @ViewBuilder private var activityGroup: some View {
        if activities.isEmpty && sleepMinutes == nil {
            NoopGroup {
                HStack {
                    Text(sleepMinutes == nil ? "No sleep recorded" : "Nothing logged yet")
                        .font(.system(size: 17))
                        .foregroundStyle(NoopInk.secondary)
                    Spacer()
                    if sleepMinutes == nil {
                        Button("Add") { showSleepAdd = true }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(NoopInk.foreground)
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
            }
        } else {
            NoopGroup {
                if let sleepMinutes {
                    NavigationLink { SleepNightScreen() } label: {
                        NoopActivityRow(symbol: "bed.double", title: "Sleep",
                                        subtitle: "Last night",
                                        stat: NoopFormat.sleepWords(sleepMinutes))
                    }
                    .buttonStyle(.plain)
                } else {
                    HStack {
                        Text("No sleep recorded")
                            .font(.system(size: 17))
                            .foregroundStyle(NoopInk.secondary)
                        Spacer()
                        Button("Add") { showSleepAdd = true }
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                }
                ForEach(activities) { activity in
                    NoopHairline().padding(.leading, 16)
                    NavigationLink(value: TabRoute.workouts) {
                        NoopActivityRow(symbol: activity.symbol, title: activity.title,
                                        subtitle: activity.subtitle, stat: activity.stat)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct TodayBottomBar: View {
    var isToday: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var router: NavRouter
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let workout = model.activeWorkout {
            Button { router.openActiveWorkout() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "figure.run")
                    Text(workout.sport)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(elapsed(workout))
                        .monospacedDigit()
                    Image(systemName: "chevron.up")
                }
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(NoopInk.onForeground(scheme))
                .padding(.horizontal, 16)
                .frame(height: 56)
                .frame(maxWidth: .infinity)
                .background(NoopInk.foreground)
            }
            .buttonStyle(.plain)
        } else if isToday {
            NoopPrimaryButton(title: "Start workout") { router.requestWorkout() }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(NoopInk.canvas(scheme))
        }
    }

    private func elapsed(_ workout: AppModel.ActiveWorkout) -> String {
        let seconds = max(0, Int(Date().timeIntervalSince(workout.start) - workout.pausedDuration))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

struct TodayActivity: Identifiable {
    let id: String
    let symbol: String
    let title: String
    let subtitle: String
    let stat: String
}

enum TodayMetric: String, Identifiable {
    case steps, effort, recovery, caloriesOut
    var id: String { rawValue }
    var title: String {
        switch self {
        case .steps: return "Steps"
        case .effort: return "How hard"
        case .recovery: return "Recovery"
        case .caloriesOut: return "Calories out"
        }
    }
}

struct TodayMetricSheet: View {
    let metric: TodayMetric
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(metric.title)
                .font(.system(size: 22, weight: .semibold))
            Text(caption)
                .font(.system(size: 15))
                .foregroundStyle(NoopInk.secondary)
            Spacer()
            Button("Close") { dismiss() }
                .buttonStyle(.plain)
                .foregroundStyle(NoopInk.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        #if os(iOS)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        #endif
    }

    private var caption: String {
        switch metric {
        case .steps: return "Steps today, counted against your step goal."
        case .effort: return "How hard: total strain from heart rate today, 0 to 21."
        case .recovery: return "Recovery is last night’s readiness, from 0 to 100."
        case .caloriesOut: return "Active calories for the day. The ring fills at 800."
        }
    }
}

struct SleepNightScreen: View {
    @EnvironmentObject private var repo: Repository

    var body: some View {
        let night = repo.sleeps.max { $0.endTs < $1.endTs }
        let day = repo.today ?? repo.days.last(where: { $0.totalSleepMin != nil })
        let minutes = day?.totalSleepMin.map { Int($0.rounded()) }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(night.map { Date(timeIntervalSince1970: TimeInterval($0.endTs)).formatted(.dateTime.month().day()) } ?? "Last night")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(NoopInk.secondary)
                Text(minutes.map(NoopFormat.sleepWords) ?? "–")
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .monospacedDigit()
                if let night {
                    Text(range(night))
                        .font(.system(size: 15))
                        .foregroundStyle(NoopInk.secondary)
                }
                if let day, day.deepMin != nil || day.remMin != nil || day.lightMin != nil {
                    stageList(day)
                } else {
                    Text("Stages need Apple Watch sleep tracking")
                        .font(.system(size: 15))
                        .foregroundStyle(NoopInk.secondary)
                }
                NoopSectionHeader(title: "Details").padding(.top, 8)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    mini("Time in bed", minutes.map(NoopFormat.sleepWords) ?? "–")
                    mini("Efficiency", day?.efficiency.map { "\(Int($0.rounded()))%" } ?? "–")
                    mini("Resting HR", day?.restingHr.map { "\($0)" } ?? night?.restingHr.map { "\($0)" } ?? "–")
                    mini("HRV", day?.avgHrv.map { "\(Int($0.rounded()))" } ?? "–")
                }
            }
            .padding(20)
        }
        .navigationTitle("Sleep")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func range(_ night: CachedSleepSession) -> String {
        let start = Date(timeIntervalSince1970: TimeInterval(night.effectiveStartTs))
        let end = Date(timeIntervalSince1970: TimeInterval(night.endTs))
        return "\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))"
    }

    private func stageList(_ day: DailyMetric) -> some View {
        let rows: [(String, Double?)] = [
            ("Awake", nil),
            ("REM", day.remMin),
            ("Core", day.lightMin),
            ("Deep", day.deepMin),
        ]
        return NoopGroup {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { NoopHairline().padding(.leading, 16) }
                HStack {
                    Text(row.0).font(.system(size: 17))
                    Spacer()
                    Text(row.1.map { NoopFormat.sleepWords(Int($0.rounded())) } ?? "–")
                        .font(.system(size: 17, weight: .semibold))
                        .monospacedDigit()
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
            }
        }
    }

    private func mini(_ label: String, _ value: String) -> some View {
        InkCard {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(NoopInk.secondary)
                Text(value)
                    .font(.system(size: 22, weight: .semibold))
                    .monospacedDigit()
            }
        }
    }
}

struct ManualSleepSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var repo: Repository
    @State private var start = Calendar.current.date(byAdding: .hour, value: -8, to: Date()) ?? Date()
    @State private var end = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add sleep")
                .font(.system(size: 22, weight: .semibold))
            DatePicker("Bedtime", selection: $start)
            DatePicker("Wake", selection: $end)
            Spacer()
            NoopPrimaryButton(title: "Save") {
                Task {
                    await repo.addManualNap(startTs: Int(start.timeIntervalSince1970),
                                            endTs: Int(end.timeIntervalSince1970))
                    dismiss()
                }
            }
        }
        .padding(20)
        #if os(iOS)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        #endif
    }
}
