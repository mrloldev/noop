import SwiftUI
import StrandDesign
import WhoopStore
#if canImport(MapKit)
import MapKit
#endif

// History and the workout summary, built to the redesign. Saved rows still come from
// the repository. Gym sets still come from the local log. A route is read from the
// on-device route store.

enum WorkoutTitles {
    static let key = "personal.workoutTitles"

    static func stored(_ id: String) -> String? {
        let map = UserDefaults.standard.dictionary(forKey: key) as? [String: String]
        let title = map?[id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? nil : title
    }

    static func save(_ title: String, id: String) {
        var map = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { map.removeValue(forKey: id) } else { map[id] = trimmed }
        UserDefaults.standard.set(map, forKey: key)
    }
}

enum WorkoutRecord {
    static func id(_ row: WorkoutRow) -> String { "\(row.startTs)|\(row.sport)" }

    static func isGym(_ sport: String) -> Bool {
        let name = sport.lowercased()
        return name == "strength" || name.contains("strength")
    }

    static func clock(_ seconds: Double?) -> String {
        let total = max(0, Int((seconds ?? 0).rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    static func when(_ startTs: Int) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(startTs))
        let day = date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        let time = date.formatted(date: .omitted, time: .shortened)
        return "\(day) · \(time)"
    }

    static func month(_ startTs: Int) -> String {
        Date(timeIntervalSince1970: TimeInterval(startTs)).formatted(.dateTime.month(.wide).year())
    }

    static func dayKey(_ startTs: Int) -> String {
        PersonalDay.todayKey(Date(timeIntervalSince1970: TimeInterval(startTs)))
    }

    static func pace(meters: Double?, seconds: Double?) -> String {
        guard let meters, let seconds, meters > 0, seconds > 0 else { return "–" }
        return UnitFormatter.paceFromSecPerKm(seconds / (meters / 1000), system: unitSystem)
    }

    static func distance(_ meters: Double?) -> String {
        guard let meters, meters > 0 else { return "–" }
        return UnitFormatter.distanceFromMeters(meters, system: unitSystem)
    }

    static var unitSystem: UnitSystem {
        UnitSystem(rawValue: UserDefaults.standard.string(forKey: UnitPrefs.systemKey) ?? "") ?? .metric
    }

    static func howHard(_ strain: Double?) -> String {
        guard let strain, strain > 0 else { return "–" }
        let value = UnitFormatter.effortValue(strain, scale: .whoop)
        return String(format: "%.1f", value)
    }

    static func splits(points: [WorkoutRoutePoint]) -> [(km: Int, seconds: Double)] {
        guard points.count >= 2 else { return [] }
        var out: [(Int, Double)] = []
        var travelled = 0.0
        var nextKm = 1000.0
        var mark = points[0].tMs
        var km = 1
        for index in 1..<points.count {
            let a = points[index - 1]
            let b = points[index]
            let leg = RouteMath.haversineMeters(RouteMath.LatLng(a.lat, a.lon), RouteMath.LatLng(b.lat, b.lon))
            guard leg.isFinite, leg >= 0, b.tMs > a.tMs else { continue }
            var remain = leg
            var cursor = a.tMs
            while travelled + remain >= nextKm {
                let need = nextKm - travelled
                let fraction = need / remain
                let at = cursor + Int64(Double(b.tMs - cursor) * fraction)
                out.append((km, Double(at - mark) / 1000))
                mark = at
                km += 1
                travelled = nextKm
                nextKm += 1000
                remain -= need
                cursor = at
                if remain <= 0.5 { break }
            }
            travelled += remain
        }
        return out.filter { $0.1 > 0 }
    }

    static func speeds(points: [WorkoutRoutePoint]) -> (max: Double?, avg: Double?, runs: Int) {
        guard points.count >= 2 else { return (nil, nil, 0) }
        var samples: [Double] = []
        var runs = 0
        var inRun = false
        for index in 1..<points.count {
            let a = points[index - 1]
            let b = points[index]
            let dt = Double(b.tMs - a.tMs) / 1000
            guard dt > 0 else { continue }
            let meters = RouteMath.haversineMeters(RouteMath.LatLng(a.lat, a.lon), RouteMath.LatLng(b.lat, b.lon))
            let kmh = (meters / dt) * 3.6
            guard kmh.isFinite, kmh >= 0, kmh < 150 else { continue }
            samples.append(kmh)
            if kmh >= 15 {
                if !inRun { runs += 1; inRun = true }
            } else {
                inRun = false
            }
        }
        guard !samples.isEmpty else { return (nil, nil, 0) }
        let avg = samples.reduce(0, +) / Double(samples.count)
        return (samples.max(), avg, runs)
    }

    static func speedText(_ kmh: Double?) -> String {
        guard let kmh else { return "–" }
        if unitSystem == .imperial {
            return String(format: "%.1f mph", kmh / 1.60934)
        }
        return String(format: "%.1f km/h", kmh)
    }

    static func muscleGroup(_ exercise: String) -> String {
        let name = exercise.lowercased()
        if name.contains("squat") || name.contains("deadlift") || name.contains("lunge") || name.contains("calf") {
            return "Legs"
        }
        if name.contains("pull") || name.contains("row") || name.contains("lat") || name.contains("curl") {
            return "Pull"
        }
        if name.contains("press") || name.contains("bench") || name.contains("tricep") || name.contains("dip") {
            return "Push"
        }
        return "Other"
    }

    static func volume(_ sets: [PersonalDay.GymSetLog]) -> Double {
        sets.reduce(0) { $0 + $1.kilograms * Double($1.reps) }
    }

    static func isRecord(_ set: PersonalDay.GymSetLog, in logs: [PersonalDay.GymSetLog]) -> Bool {
        let earlier = logs.filter {
            $0.exercise.caseInsensitiveCompare(set.exercise) == .orderedSame && $0.day < set.day
        }
        guard !earlier.isEmpty else { return false }
        let best = earlier.map(\.kilograms).max() ?? 0
        return set.kilograms > best
    }
}

struct WorkoutHistoryView: View {
    @EnvironmentObject private var repo: Repository
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [WorkoutRow] = []
    @State private var logs: [PersonalDay.GymSetLog] = []
    @State private var segment = 0
    @State private var showGym = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Picker("History", selection: $segment) {
                    Text("Workouts").tag(0)
                    Text("Progress").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.top, 8)
                if segment == 0 {
                    weekCard.padding(.top, 16)
                    if rows.isEmpty {
                        NoopEmptyState(symbol: "dumbbell", title: "No workouts yet")
                        NoopPrimaryButton(title: "Start Push") { startPush() }
                            .padding(.top, 24)
                    } else {
                        monthList.padding(.top, 32)
                    }
                } else {
                    progressOverview.padding(.top, 24)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background(NoopInk.canvas(scheme).ignoresSafeArea())
        .navigationTitle("History")
        .task { await reload() }
        .sheet(isPresented: $showGym) { GymTodaySheet() }
    }

    private var weekCard: some View {
        let week = rows.filter { isThisWeek($0.startTs) }
        let seconds = week.compactMap(\.durationS).reduce(0, +)
        let volume = weekVolume(week)
        return InkCard {
            VStack(alignment: .leading, spacing: 16) {
                NoopStatStrip(items: [
                    ("Workouts", "\(week.count)"),
                    ("Time", WorkoutRecord.clock(seconds)),
                    ("Volume", volume),
                ])
                weekDots
            }
        }
    }

    private var weekDots: some View {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        return HStack {
            ForEach(days, id: \.timeIntervalSince1970) { date in
                let done = rows.contains { calendar.isDate(Date(timeIntervalSince1970: TimeInterval($0.startTs)), inSameDayAs: date) }
                VStack(spacing: 6) {
                    Text(date.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(NoopInk.secondary)
                    Circle()
                        .fill(done ? NoopInk.foreground : Color.clear)
                        .overlay(Circle().stroke(NoopInk.foreground, lineWidth: done ? 0 : 1))
                        .frame(width: 8, height: 8)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var monthList: some View {
        let groups = Dictionary(grouping: rows) { WorkoutRecord.month($0.startTs) }
        let order = groups.keys.sorted { lhs, rhs in
            let a = groups[lhs]?.map(\.startTs).max() ?? 0
            let b = groups[rhs]?.map(\.startTs).max() ?? 0
            return a > b
        }
        return VStack(alignment: .leading, spacing: 24) {
            ForEach(order, id: \.self) { month in
                VStack(alignment: .leading, spacing: 8) {
                    NoopSectionHeader(title: month)
                    NoopGroup {
                        let items = (groups[month] ?? []).sorted { $0.startTs > $1.startTs }
                        ForEach(Array(items.enumerated()), id: \.offset) { index, row in
                            if index > 0 { NoopHairline() }
                            NavigationLink {
                                historyDestination(row)
                            } label: {
                                historyRow(row)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func historyDestination(_ row: WorkoutRow) -> some View {
        if WorkoutRecord.isGym(row.sport) {
            GymSessionDetail(row: row, logs: logs)
        } else {
            ActivitySummaryView(row: row)
        }
    }

    private func historyRow(_ row: WorkoutRow) -> some View {
        let title = WorkoutTitles.stored(WorkoutRecord.id(row)) ?? WorkoutSource.displaySport(row.sport)
        let minutes = Int(((row.durationS ?? 0) / 60).rounded())
        let extra = WorkoutRecord.isGym(row.sport) ? gymVolumeCaption(row) : WorkoutRecord.distance(row.distanceM)
        let record = dayHasRecord(row)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NoopInk.foreground)
                    .lineLimit(1)
                Text("\(WorkoutRecord.when(row.startTs)) · \(minutes) min · \(extra)")
                    .font(.system(size: 15))
                    .foregroundStyle(NoopInk.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if record {
                Text("PR")
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .overlay(Capsule().stroke(NoopInk.foreground, lineWidth: 1))
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(NoopInk.tertiary)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 72)
        .contentShape(Rectangle())
    }

    private var progressOverview: some View {
        VStack(alignment: .leading, spacing: 24) {
            NoopSectionHeader(title: "This month")
            muscleBars
            NoopSectionHeader(title: "Top exercises")
            NoopGroup {
                if topExercises.isEmpty {
                    Text("No sets logged yet")
                        .font(.system(size: 17))
                        .foregroundStyle(NoopInk.secondary)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 52)
                } else {
                    ForEach(Array(topExercises.enumerated()), id: \.element.name) { index, item in
                        if index > 0 { NoopHairline() }
                        NavigationLink {
                            ExerciseProgressView(exercise: item.name, logs: logs)
                        } label: {
                            NoopNavRow(symbol: "dumbbell", title: item.name, caption: "\(item.count)")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            NoopSectionHeader(title: "Body weight")
            InkCard {
                InkLineChart(values: weightSeries)
                    .frame(height: 140)
            }
        }
    }

    private var muscleBars: some View {
        let month = PersonalDay.todayKey().prefix(7)
        let monthLogs = logs.filter { $0.day.hasPrefix(month) }
        let names = ["Push", "Pull", "Legs", "Other"]
        let counts = names.map { name in monthLogs.filter { WorkoutRecord.muscleGroup($0.exercise) == name }.count }
        let maxCount = max(counts.max() ?? 1, 1)
        return VStack(spacing: 10) {
            ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                HStack(spacing: 12) {
                    Text(name)
                        .font(.system(size: 15))
                        .frame(width: 52, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(NoopInk.track(scheme))
                            Capsule().fill(NoopInk.foreground)
                                .frame(width: geo.size.width * CGFloat(counts[index]) / CGFloat(maxCount))
                        }
                    }
                    .frame(height: 8)
                    Text("\(counts[index])")
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                        .frame(width: 28, alignment: .trailing)
                }
            }
        }
    }

    private var topExercises: [(name: String, count: Int)] {
        var days: [String: Set<String>] = [:]
        for log in logs {
            days[log.exercise, default: []].insert(log.day)
        }
        return days.map { ($0.key, $0.value.count) }
            .sorted { $0.1 > $1.1 }
            .prefix(8)
            .map { (name: $0.0, count: $0.1) }
    }

    private var weightSeries: [Double] {
        PersonalDay.decodeWeights(UserDefaults.standard.data(forKey: PersonalDay.weightLogKey))
            .sorted { $0.day < $1.day }
            .map(\.kg)
    }

    private func isThisWeek(_ startTs: Int) -> Bool {
        let date = Date(timeIntervalSince1970: TimeInterval(startTs))
        return Calendar.current.isDate(date, equalTo: Date(), toGranularity: .weekOfYear)
    }

    private func weekVolume(_ week: [WorkoutRow]) -> String {
        let days = Set(week.filter { WorkoutRecord.isGym($0.sport) }.map { WorkoutRecord.dayKey($0.startTs) })
        let sets = logs.filter { days.contains($0.day) }
        let kg = WorkoutRecord.volume(sets)
        guard kg > 0 else { return "–" }
        return "\(Int(kg.rounded())) kg"
    }

    private func gymVolumeCaption(_ row: WorkoutRow) -> String {
        let day = WorkoutRecord.dayKey(row.startTs)
        let kg = WorkoutRecord.volume(logs.filter { $0.day == day })
        guard kg > 0 else { return "–" }
        return "\(Int(kg.rounded())) kg"
    }

    private func dayHasRecord(_ row: WorkoutRow) -> Bool {
        guard WorkoutRecord.isGym(row.sport) else { return false }
        let day = WorkoutRecord.dayKey(row.startTs)
        return logs.contains { $0.day == day && WorkoutRecord.isRecord($0, in: logs) }
    }

    private func startPush() {
        let push = PersonalDay.starterRoutines[0]
        let pick = PersonalDay.beginTracking(PersonalDay.choosing(push, day: PersonalDay.todayKey()),
                                              exercise: push.exercises.first ?? "")
        UserDefaults.standard.set(PersonalDay.encodePick(pick), forKey: PersonalDay.gymPickKey)
        if model.activeWorkout == nil { model.startWorkout(sport: "Strength") }
        showGym = true
    }

    private func reload() async {
        rows = await repo.workoutRows(days: 4000)
        logs = PersonalDay.decodeSets(UserDefaults.standard.data(forKey: PersonalDay.gymSetsKey))
    }
}

struct ActivitySummaryView: View {
    let row: WorkoutRow
    var route: WorkoutRoute? = nil
    var heartRates: [Int] = []
    var justFinished = false
    var onSave: (() -> Void)? = nil
    var onDiscard: (() -> Void)? = nil

    @EnvironmentObject private var repo: Repository
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var loadedRoute: WorkoutRoute?
    @State private var loadedRates: [Int] = []
    @State private var title = ""
    @State private var confirmDelete = false
    @FocusState private var renaming: Bool

    private var shownRoute: WorkoutRoute? { route ?? loadedRoute }
    private var points: [RouteMath.LatLng] {
        guard let shownRoute else { return [] }
        return RouteMath.decode(shownRoute.polyline)
    }
    private var timed: [WorkoutRoutePoint] { shownRoute?.points ?? [] }
    private var rates: [Int] { heartRates.isEmpty ? loadedRates : heartRates }
    private var wind: Bool { row.sport.caseInsensitiveCompare("Windsurfing") == .orderedSame }
    private var hasRoute: Bool { points.count >= 2 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if hasRoute {
                    InkRouteMap(points: points)
                        .frame(height: 240)
                        .frame(maxWidth: .infinity)
                }
                titleField
                    .padding(.horizontal, 20)
                    .padding(.top, hasRoute ? 20 : 8)
                hero
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                detailGrid
                    .padding(.horizontal, 20)
                    .padding(.top, 24)
                if !WorkoutRecord.splits(points: timed).isEmpty {
                    splits
                        .padding(.horizontal, 20)
                        .padding(.top, 32)
                }
                charts
                    .padding(.horizontal, 20)
                    .padding(.top, 32)
            }
            .padding(.bottom, 24)
        }
        .background(NoopInk.canvas(scheme).ignoresSafeArea())
        .navigationTitle(WorkoutRecord.when(row.startTs))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if justFinished {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Rename") { renaming = true }
                    ShareLink(item: shareText) { Text("Share") }
                    if canDelete {
                        Button("Delete", role: .destructive) { confirmDelete = true }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(NoopInk.foreground)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if justFinished {
                NoopPrimaryButton(title: row.sport == "Running" ? "Save run" : "Save") {
                    onSave?()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(NoopInk.canvas(scheme))
            }
        }
        .confirmationDialog("Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { remove() }
            Button("Cancel", role: .cancel) { }
        }
        .task { await load() }
        .onAppear {
            title = WorkoutTitles.stored(WorkoutRecord.id(row)) ?? WorkoutSource.displaySport(row.sport)
        }
    }

    private var titleField: some View {
        HStack(spacing: 8) {
            TextField("Workout", text: $title)
                .font(.system(size: 22, weight: .semibold))
                .focused($renaming)
                .onChangeCompat(of: title) { next in
                    WorkoutTitles.save(next, id: WorkoutRecord.id(row))
                }
            Image(systemName: "pencil")
                .foregroundStyle(NoopInk.tertiary)
        }
    }

    private var hero: some View {
        let items = [
            ("Distance", WorkoutRecord.distance(row.distanceM ?? shownRoute?.distanceM)),
            ("Time", WorkoutRecord.clock(row.durationS)),
            ("Avg pace", WorkoutRecord.pace(meters: row.distanceM ?? shownRoute?.distanceM, seconds: row.durationS)),
        ]
        return HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 {
                    Rectangle().fill(NoopInk.border(scheme)).frame(width: NoopLine.hairline, height: 36)
                }
                VStack(spacing: 4) {
                    Text(item.1)
                        .font(.system(size: 28, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(item.0)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(NoopInk.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var detailGrid: some View {
        let speed = WorkoutRecord.speeds(points: timed)
        let items: [(String, String)] = wind
            ? [("Max speed", WorkoutRecord.speedText(speed.max)),
               ("Avg speed", WorkoutRecord.speedText(speed.avg)),
               ("Distance", WorkoutRecord.distance(row.distanceM ?? shownRoute?.distanceM)),
               ("Runs", speed.runs > 0 ? "\(speed.runs)" : "–"),
               ("Avg HR", row.avgHr.map(String.init) ?? "–"),
               ("Calories", calories)]
            : [("Elevation", "–"),
               ("Avg HR", row.avgHr.map(String.init) ?? "–"),
               ("Max HR", row.maxHr.map(String.init) ?? "–"),
               ("Calories", calories),
               ("Cadence", "–"),
               ("How hard", WorkoutRecord.howHard(row.strain))]
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                InkCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.1)
                            .font(.system(size: 17, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(item.0)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(NoopInk.secondary)
                    }
                }
            }
        }
    }

    private var splits: some View {
        let rows = WorkoutRecord.splits(points: timed)
        let fastest = rows.map(\.seconds).min() ?? 1
        return VStack(alignment: .leading, spacing: 8) {
            NoopSectionHeader(title: "Splits")
            NoopGroup {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, split in
                    if index > 0 { NoopHairline() }
                    HStack(spacing: 12) {
                        Text("\(split.km)")
                            .font(.system(size: 17, weight: split.seconds == fastest ? .bold : .regular))
                            .monospacedDigit()
                            .frame(width: 24, alignment: .leading)
                        GeometryReader { geo in
                            Capsule()
                                .fill(NoopInk.foreground)
                                .frame(width: geo.size.width * CGFloat(min(1, fastest / split.seconds)), height: 6)
                                .frame(maxHeight: .infinity, alignment: .center)
                        }
                        .frame(height: 20)
                        Text(WorkoutRecord.pace(meters: 1000, seconds: split.seconds))
                            .font(.system(size: 15, weight: split.seconds == fastest ? .bold : .regular))
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                }
            }
        }
    }

    private var charts: some View {
        let paces = WorkoutRecord.splits(points: timed).map { 1000 / $0.seconds }
        return VStack(alignment: .leading, spacing: 16) {
            if paces.count >= 2 {
                NoopSectionHeader(title: "Pace")
                InkCard {
                    InkLineChart(values: paces).frame(height: 140)
                }
            }
            if rates.count >= 2 {
                NoopSectionHeader(title: "Heart rate")
                InkCard {
                    InkLineChart(values: rates.map(Double.init)).frame(height: 140)
                }
            }
        }
    }

    private var calories: String {
        guard let kcal = row.energyKcal, kcal > 0 else { return "–" }
        return NoopFormat.grouped(Int(kcal.rounded()))
    }

    private var shareText: String {
        "\(title)\n\(WorkoutRecord.when(row.startTs))\n\(WorkoutRecord.distance(row.distanceM)) · \(WorkoutRecord.clock(row.durationS))"
    }

    private var canDelete: Bool {
        if justFinished { return true }
        switch WorkoutSource.classify(row.source) {
        case .manual, .detected: return true
        default: return false
        }
    }

    private func load() async {
        if route == nil {
            loadedRoute = RouteStore.loadWithPoints(startTs: row.startTs, sport: row.sport)
        }
        if heartRates.isEmpty {
            let samples = await repo.hrSamples(from: row.startTs, to: max(row.endTs, row.startTs + 1), limit: 2000)
            loadedRates = samples.map(\.bpm)
        }
    }

    private func remove() {
        if justFinished {
            onDiscard?()
            return
        }
        Task {
            await repo.deleteWorkout(row)
            RouteStore.remove(startTs: row.startTs, sport: row.sport)
            dismiss()
        }
    }
}

struct FinishSummary: View {
    var onFinished: () -> Void
    @EnvironmentObject private var model: AppModel
    @State private var row: WorkoutRow?
    @State private var route: WorkoutRoute?
    @State private var rates: [Int] = []

    var body: some View {
        NavigationStack {
            if let row {
                ActivitySummaryView(row: row, route: route, heartRates: rates, justFinished: true, onSave: {
                    model.endWorkout()
                    onFinished()
                }, onDiscard: {
                    model.discardWorkout()
                    onFinished()
                })
            }
        }
        .onAppear(perform: snapshot)
    }

    private func snapshot() {
        guard row == nil, let workout = model.activeWorkout else { return }
        let end = Date()
        let samples = workout.samples
        let avg = samples.isEmpty ? nil : Int((Double(samples.map(\.bpm).reduce(0, +)) / Double(samples.count)).rounded())
        let captured = model.gpsRecorder.capturedRoute()
        route = captured
        rates = samples.map(\.bpm)
        let meters = captured?.distanceM ?? model.gpsRecorder.distanceM
        row = WorkoutRow(
            startTs: Int(workout.start.timeIntervalSince1970),
            endTs: Int(end.timeIntervalSince1970),
            sport: workout.sport,
            source: "manual",
            durationS: workout.elapsed(at: end),
            energyKcal: nil,
            avgHr: avg,
            maxHr: workout.savedPeak,
            strain: workout.liveStrain > 0 ? workout.liveStrain : nil,
            distanceM: meters > 0 ? meters : nil,
            zonesJSON: nil,
            notes: nil,
            steps: nil)
    }
}

struct GymSessionDetail: View {
    let row: WorkoutRow
    let logs: [PersonalDay.GymSetLog]
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var showGym = false

    private var day: String { WorkoutRecord.dayKey(row.startTs) }
    private var dayLogs: [PersonalDay.GymSetLog] { logs.filter { $0.day == day } }
    private var names: [String] {
        var seen: [String] = []
        for log in dayLogs where !seen.contains(where: { $0.caseInsensitiveCompare(log.exercise) == .orderedSame }) {
            seen.append(log.exercise)
        }
        return seen
    }
    private var records: Int { dayLogs.filter { WorkoutRecord.isRecord($0, in: logs) }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                NoopStatStrip(items: [
                    ("Duration", WorkoutRecord.clock(row.durationS)),
                    ("Volume", volumeText),
                    ("Sets", "\(dayLogs.count)"),
                    ("PRs", records > 0 ? "\(records)" : "–"),
                ])
                ForEach(names, id: \.self) { name in
                    VStack(alignment: .leading, spacing: 8) {
                        NavigationLink {
                            ExerciseProgressView(exercise: name, logs: logs)
                        } label: {
                            HStack {
                                Text(name)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(NoopInk.foreground)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(NoopInk.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                        let sets = PersonalDay.sessionSets(exercise: name, day: day, in: logs)
                        let best = sets.map { $0.kilograms * Double($0.reps) }.max()
                        NoopGroup {
                            ForEach(Array(sets.enumerated()), id: \.element.id) { _, set in
                                let bold = best != nil && abs(set.kilograms * Double(set.reps) - (best ?? 0)) < 0.01
                                Text("\((set.index ?? 0) + 1)  \(mass(set.kilograms)) × \(set.reps)")
                                    .font(.system(size: 17, weight: bold ? .bold : .regular, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 44)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(NoopInk.canvas(scheme).ignoresSafeArea())
        .navigationTitle(WorkoutRecord.when(row.startTs))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .safeAreaInset(edge: .bottom) {
            NoopPrimaryButton(title: "Repeat workout") { repeatSession() }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(NoopInk.canvas(scheme))
        }
        .sheet(isPresented: $showGym) { GymTodaySheet() }
    }

    private var volumeText: String {
        let kg = WorkoutRecord.volume(dayLogs)
        guard kg > 0 else { return "–" }
        return "\(Int(kg.rounded())) kg"
    }

    private func mass(_ kilograms: Double) -> String {
        let system = WorkoutRecord.unitSystem
        let shown = LiftFormat.display(fromKilograms: kilograms, system: system)
        let unit = system == .imperial ? "lb" : "kg"
        return "\(LiftFormat.trim(shown)) \(unit)"
    }

    private func repeatSession() {
        let exercises = names.isEmpty ? PersonalDay.starterRoutines[0].exercises : names
        var rows = PersonalDay.ensuredRoutines().filter { $0.id != "repeat-session" }
        rows.append(PersonalDay.GymRoutine(id: "repeat-session", name: "Repeated",
                                            exercises: exercises,
                                            sets: Array(repeating: 3, count: exercises.count)))
        rows = PersonalDay.pinningStarters(rows)
        UserDefaults.standard.set(PersonalDay.encodeRoutines(rows), forKey: PersonalDay.gymRoutinesKey)
        let pick = PersonalDay.beginTracking(
            PersonalDay.choosing(rows.first { $0.id == "repeat-session" } ?? rows[0], day: PersonalDay.todayKey()),
            exercise: exercises.first ?? "")
        UserDefaults.standard.set(PersonalDay.encodePick(pick), forKey: PersonalDay.gymPickKey)
        if model.activeWorkout == nil { model.startWorkout(sport: "Strength") }
        showGym = true
    }
}

struct ExerciseProgressView: View {
    let exercise: String
    let logs: [PersonalDay.GymSetLog]
    @Environment(\.colorScheme) private var scheme
    @State private var segment = 0
    @State private var metric = 0
    @State private var range = 3

    private var days: [PersonalDay.GymDaySets] { PersonalDay.history(exercise: exercise, in: logs) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("View", selection: $segment) {
                    Text("Summary").tag(0)
                    Text("History").tag(1)
                }
                .pickerStyle(.segmented)
                if segment == 0 {
                    summary
                } else {
                    history
                }
            }
            .padding(20)
        }
        .background(NoopInk.canvas(scheme).ignoresSafeArea())
        .navigationTitle(exercise)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 16) {
            InkCard {
                if series.count >= 2 {
                    InkLineChart(values: series).frame(height: 200)
                } else if series.count == 1 {
                    Text("Log 2 more sessions to see a trend")
                        .font(.system(size: 15))
                        .foregroundStyle(NoopInk.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    Text("No sets logged yet")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 120)
                }
            }
            chipRow(["Heaviest", "1RM", "Best set", "Session"], selection: $metric)
            Picker("Range", selection: $range) {
                Text("1M").tag(0)
                Text("3M").tag(1)
                Text("1Y").tag(2)
                Text("All").tag(3)
            }
            .pickerStyle(.segmented)
            NoopSectionHeader(title: "Personal records")
            NoopGroup {
                recordRow("Heaviest weight", heaviest.map { "\(mass($0.kilograms)) · \($0.day)" })
                NoopHairline()
                recordRow("Best 1RM", bestOne.map { "\(massValue($0.kilograms * (1 + Double($0.reps) / 30))) · \($0.day)" })
                NoopHairline()
                recordRow("Best set volume", bestSet.map { "\(Int(($0.kilograms * Double($0.reps)).rounded())) kg · \($0.day)" })
                NoopHairline()
                recordRow("Best session volume", bestSession)
            }
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 16) {
            if days.isEmpty {
                Text("No sets logged yet")
                    .font(.system(size: 17))
                    .foregroundStyle(NoopInk.secondary)
            } else {
                ForEach(days.reversed(), id: \.day) { day in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(day.day)
                            .font(.system(size: 15))
                            .foregroundStyle(NoopInk.secondary)
                        let sets = PersonalDay.sessionSets(exercise: exercise, day: day.day, in: logs)
                        NoopGroup {
                            ForEach(sets) { set in
                                Text("\((set.index ?? 0) + 1)  \(mass(set.kilograms)) × \(set.reps)")
                                    .font(.system(size: 17, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 44)
                            }
                        }
                    }
                }
            }
        }
    }

    private func chipRow(_ titles: [String], selection: Binding<Int>) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                    Button { selection.wrappedValue = index } label: {
                        Text(title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(selection.wrappedValue == index ? NoopInk.onForeground(scheme) : NoopInk.foreground)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background {
                                Capsule().fill(selection.wrappedValue == index ? NoopInk.foreground : Color.clear)
                                Capsule().stroke(NoopInk.border(scheme), lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func recordRow(_ title: String, _ value: String?) -> some View {
        HStack {
            Text(title).font(.system(size: 17))
            Spacer()
            Text(value ?? "–")
                .font(.system(size: 15))
                .foregroundStyle(NoopInk.secondary)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
    }

    private var ranged: [PersonalDay.GymDaySets] {
        let cutoff: String? = {
            let calendar = Calendar.current
            let months = [1, 3, 12, 10_000][range]
            guard months < 1000, let date = calendar.date(byAdding: .month, value: -months, to: Date()) else { return nil }
            return PersonalDay.todayKey(date)
        }()
        guard let cutoff else { return days }
        return days.filter { $0.day >= cutoff }
    }

    private var series: [Double] {
        ranged.map { day in
            let sets = day.sets
            switch metric {
            case 1:
                return sets.map { $0.kilograms * (1 + Double($0.reps) / 30) }.max() ?? 0
            case 2:
                return sets.map { $0.kilograms * Double($0.reps) }.max() ?? 0
            case 3:
                return sets.reduce(0) { $0 + $1.kilograms * Double($1.reps) }
            default:
                return sets.map(\.kilograms).max() ?? 0
            }
        }
    }

    private var heaviest: PersonalDay.GymSetLog? { logs.filter { $0.exercise.caseInsensitiveCompare(exercise) == .orderedSame }.max { $0.kilograms < $1.kilograms } }
    private var bestOne: PersonalDay.GymSetLog? {
        logs.filter { $0.exercise.caseInsensitiveCompare(exercise) == .orderedSame }
            .max { ($0.kilograms * (1 + Double($0.reps) / 30)) < ($1.kilograms * (1 + Double($1.reps) / 30)) }
    }
    private var bestSet: PersonalDay.GymSetLog? {
        logs.filter { $0.exercise.caseInsensitiveCompare(exercise) == .orderedSame }
            .max { ($0.kilograms * Double($0.reps)) < ($1.kilograms * Double($1.reps)) }
    }
    private var bestSession: String? {
        let grouped = Dictionary(grouping: logs.filter { $0.exercise.caseInsensitiveCompare(exercise) == .orderedSame }, by: \.day)
        guard let best = grouped.max(by: { WorkoutRecord.volume($0.value) < WorkoutRecord.volume($1.value) }) else { return nil }
        let kg = WorkoutRecord.volume(best.value)
        guard kg > 0 else { return nil }
        return "\(Int(kg.rounded())) kg · \(best.key)"
    }

    private func mass(_ kilograms: Double) -> String { massValue(kilograms) }
    private func massValue(_ kilograms: Double) -> String {
        let system = WorkoutRecord.unitSystem
        let shown = LiftFormat.display(fromKilograms: kilograms, system: system)
        return "\(LiftFormat.trim(shown)) \(system == .imperial ? "lb" : "kg")"
    }
}

struct InkLineChart: View {
    var values: [Double]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            let nums = values.filter(\.isFinite)
            let low = nums.min() ?? 0
            let high = nums.max() ?? 1
            let span = max(high - low, 0.001)
            Path { path in
                for (index, value) in nums.enumerated() {
                    let x = geo.size.width * CGFloat(index) / CGFloat(max(nums.count - 1, 1))
                    let y = geo.size.height * (1 - CGFloat((value - low) / span))
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(NoopInk.foreground, lineWidth: 2)
            Path { path in
                guard let first = nums.first, let last = nums.last else { return }
                path.move(to: CGPoint(x: 0, y: geo.size.height))
                for (index, value) in nums.enumerated() {
                    let x = geo.size.width * CGFloat(index) / CGFloat(max(nums.count - 1, 1))
                    let y = geo.size.height * (1 - CGFloat((value - low) / span))
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                path.closeSubpath()
                _ = first
                _ = last
            }
            .fill(NoopInk.foreground.opacity(0.10))
        }
    }
}

#if canImport(MapKit) && canImport(UIKit)
struct InkRouteMap: UIViewRepresentable {
    let points: [RouteMath.LatLng]

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.pointOfInterestFilter = .excludingAll
        map.overrideUserInterfaceStyle = .light
        draw(map)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) { draw(map) }

    private func draw(_ map: MKMapView) {
        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations)
        let coords = points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        guard coords.count >= 2 else { return }
        let line = MKPolyline(coordinates: coords, count: coords.count)
        map.addOverlay(line)
        let start = MKPointAnnotation()
        start.coordinate = coords[0]
        start.title = "Start"
        let end = MKPointAnnotation()
        end.coordinate = coords[coords.count - 1]
        end.title = "End"
        map.addAnnotations([start, end])
        map.setVisibleMapRect(line.boundingMapRect, edgePadding: UIEdgeInsets(top: 28, left: 28, bottom: 28, right: 28), animated: false)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.strokeColor = .black
            renderer.lineWidth = 4
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            let filled = annotation.title == "End"
            let view = MKAnnotationView(annotation: annotation, reuseIdentifier: filled ? "end" : "start")
            view.frame = CGRect(x: 0, y: 0, width: 14, height: 14)
            view.layer.cornerRadius = 7
            view.backgroundColor = filled ? .black : .clear
            view.layer.borderColor = UIColor.black.cgColor
            view.layer.borderWidth = 2
            return view
        }
    }
}
#elseif canImport(MapKit) && canImport(AppKit)
struct InkRouteMap: NSViewRepresentable {
    let points: [RouteMath.LatLng]
    func makeNSView(context: Context) -> MKMapView { MKMapView() }
    func updateNSView(_ map: MKMapView, context: Context) {}
}
#else
struct InkRouteMap: View {
    let points: [RouteMath.LatLng]
    var body: some View { Color.clear.frame(height: 240) }
}
#endif
