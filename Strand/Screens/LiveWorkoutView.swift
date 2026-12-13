import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

/// Live workout mode (#238) — the in-exercise screen: a big live heart rate, the current HR zone,
/// elapsed time, and live effort building, all from the SAME live feed and scorers the rest of the
/// app uses (no invented numbers). Presented while a manual workout is active, entered from the
/// Start-workout control on Live. End stops the workout and dismisses.
///
/// Live HR is the smoothed `AppModel.bpm`; the zone is derived from the user's HR-max via the shared
/// `HRZones` model; elapsed time ticks from the workout's start (a TimelineView, no manual Timer);
/// effort is the running `ActiveWorkout.liveStrain` (StrainScorer over the captured window).
struct LiveWorkoutView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    // PERF (scroll/recompose): this screen deliberately does NOT observe `LiveState` directly. A connected
    // strap publishes `LiveState` ~1 Hz (HR + each R-R packet, plus sensor frames), and an
    // `@EnvironmentObject live` here would invalidate the WHOLE body on every tick — the HR hero, effort
    // gauge, zone rail and stats grid all re-evaluate even though they read from `model` (smoothed bpm +
    // scorers), not `live`. The only region that genuinely needs `live` is the additive sensor readout
    // (speed / cadence / power), so it's extracted into the small `SensorRowIfPresent` leaf below that
    // owns its OWN `@EnvironmentObject live`. A sensor/R-R packet now re-renders just that row, not the
    // hero. (`model.live` is its own ObservableObject, so the leaf's `live` is the one that sees the
    // @Published changes — exactly as the parent's direct observation did before.)
    let onClose: () -> Void

    /// Effort display scale (#268) — routes the live Effort read-out through the shared helper so it
    /// matches every other surface. Display-only; the captured value stays stored 0–100.
    @AppStorage(UnitPrefs.effortScaleKey) private var effortScaleRaw = EffortScale.hundred.rawValue
    private var effortScale: EffortScale { UnitPrefs.resolveEffortScale(effortScaleRaw) }

    /// Keep the screen awake while recording (#703). Opt-in, default off; the toggle lives in Settings.
    /// Read here so we can hold the idle timer off only while this in-exercise screen is up and release it
    /// the moment it leaves, which is exactly the bounded usage Apple asks for. iOS-only (no-op on Mac).
    @AppStorage("workoutKeepScreenOn") private var keepScreenOn = false

    /// Guards the destructive End action behind a confirm (#517) — a stray tap on the compact exit
    /// control must not end the workout instantly with no way back.
    @State private var showEndConfirm = false
    @State private var showDeleteConfirm = false
    @State private var showSummary = false

    private var zoneSet: HRZoneSet { model.profile.hrZoneSet }
    private var zone: Int { model.bpm.map { zoneSet.zoneNumber(forBPM: Double($0)) } ?? 0 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text(statusLine)
                    .font(StrandFont.footnote)
                    .foregroundStyle(NoopInk.onForeground(scheme).opacity(0.6))
                timeBlock
                heartRateBlock
                DistancePaceRowIfPresent(recorder: model.gpsRecorder)
                summaryRow
                SensorRowIfPresent()
            }
            .screenPadding()
            .padding(.vertical, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        #if os(iOS)
        // #697/#horizontal-swipe parity, see ScreenScaffold. This is the full-screen in-exercise
        // tracker, up for the whole workout, so worth the same defensive fix.
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        #endif
        // Floating end / elapsed / sport-type controls sit in the bottom safe area so the scroll
        // content never owns the chrome and the timer can stay screen-centered.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomControlRow
        }
        .background(NoopInk.foreground.ignoresSafeArea())
        // If the workout ended elsewhere (process restart cleared it), close the screen.
        .onChangeCompat(of: model.activeWorkout == nil) { gone in if gone { onClose() } }
        // Arm the realtime HR stream while the in-exercise screen is up (#681). On a WHOOP 5/MG live HR
        // only flows while the puffin realtime stream is armed; previously only the Live tab armed it, so
        // starting a manual workout straight from Workouts (Live never opened) left `model.bpm == nil` —
        // captureWorkoutSample bailed on every sample and endWorkout silently discarded the empty
        // session. Ref-counted in AppModel, so when this sheet sits over an already-armed Live tab the
        // two balance and neither disarms the other (mirrors Android LiveWorkoutScreen's DisposableEffect
        // requestRealtimeHr/releaseRealtimeHr). Balanced: one start on appear, one stop on disappear.
        .onAppear {
            model.startRealtimeHR()
            // Hold the display awake for the session only if the user opted in (#703).
            if keepScreenOn { ScreenIdle.keepAwake(true) }
        }
        .onDisappear {
            model.stopRealtimeHR()
            // Always release on the way out so the system idle timer resumes. Even if the toggle was
            // flipped off mid-workout, this clears any hold we placed.
            ScreenIdle.keepAwake(false)
        }
        // Confirm before ending (#517): ending still requires an explicit confirm so a stray tap on the
        // compact exit control cannot discard the in-progress recording with no way back.
        .alert("End this workout?",
               isPresented: $showEndConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("End", role: .destructive) {
                model.endWorkout()
                onClose()
            }
        } message: {
            Text("This stops recording and saves what's captured so far. It can't be resumed.")
        }
        .confirmationDialog("Delete", isPresented: $showDeleteConfirm,
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                model.discardWorkout()
                onClose()
            }
            Button("Cancel", role: .cancel) { }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showSummary) {
            FinishSummary {
                showSummary = false
                onClose()
            }
        }
        #endif
    }

    private var statusLine: String {
        if model.activeWorkout?.isPaused == true { return "Paused" }
        return model.activeWorkout?.sport ?? "Workout"
    }

    /// Centered elapsed-time stack — same TimelineView source as before; card chrome removed so
    /// TIME sits as a free hero metric above heart rate.
    private var timeBlock: some View {
        Group {
            if let workout = model.activeWorkout {
                VStack(spacing: NoopMetrics.space1) {
                    Text("Time")
                        .font(StrandFont.footnote)
                        .foregroundStyle(NoopInk.onForeground(scheme).opacity(0.6))
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(Self.elapsed(seconds: workout.elapsed()))
                            .font(StrandFont.number(56)).monospacedDigit()
                            .foregroundStyle(NoopInk.onForeground(scheme))
                            .contentTransition(.numericText())
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// Centered live HR stack — bpm unit sits under the value; the zone capsule moved to `zoneSection`.
    private var heartRateBlock: some View {
        VStack(spacing: 4) {
            Text("Heart rate")
                .font(StrandFont.footnote)
                .foregroundStyle(NoopInk.onForeground(scheme).opacity(0.6))
            if let bpm = model.bpm {
                CountUpText(value: Double(bpm),
                            format: { "\(Int($0.rounded()))" },
                            font: StrandFont.rounded(72, weight: .semibold),
                            color: NoopInk.onForeground(scheme))
            } else {
                Text("—")
                    .font(StrandFont.rounded(72, weight: .semibold))
                    .foregroundStyle(NoopInk.onForeground(scheme))
            }
            Text(zone >= 1 ? "Zone \(zone)" : "bpm")
                .font(StrandFont.footnote)
                .foregroundStyle(NoopInk.onForeground(scheme).opacity(0.6))
        }
        .frame(maxWidth: .infinity)
    }

    private var summaryRow: some View {
        let workout = model.activeWorkout
        let strain = workout?.liveStrain ?? 0
        return HStack(spacing: 8) {
            summary("Average", (workout?.avgHr ?? 0) > 0 ? "\(workout!.avgHr)" : "—")
            summary("Peak", (workout?.peakHr ?? 0) > 0 ? "\(workout!.peakHr)" : "—")
            summary("How hard", UnitFormatter.effortDisplay(strain, scale: effortScale))
        }
    }

    private func summary(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(StrandFont.number(28))
                .foregroundStyle(NoopInk.onForeground(scheme))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(StrandFont.footnote)
                .foregroundStyle(NoopInk.onForeground(scheme).opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private var bottomControlRow: some View {
        let paused = model.activeWorkout?.isPaused == true
        return VStack(spacing: 12) {
            Button(paused ? "Resume" : "Pause") { model.toggleWorkoutPause() }
                .buttonStyle(.plain)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(NoopInk.foreground)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(NoopInk.onForeground(scheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityLabel(Text(paused ? "Resume" : "Pause"))
            Text(shortSession ? "Too short to save" : "Hold to finish")
                .font(.system(size: 15))
                .foregroundStyle(NoopInk.onForeground(scheme).opacity(0.6))
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 1) {
                    guard !shortSession else { return }
                    #if os(iOS)
                    showSummary = true
                    #else
                    model.endWorkout()
                    onClose()
                    #endif
                }
                .accessibilityLabel(Text("Finish"))
                .accessibilityHint(Text("Hold to stop recording and save"))
            Button("Delete") { showDeleteConfirm = true }
                .buttonStyle(.plain)
                .font(StrandFont.footnote)
                .foregroundStyle(NoopInk.onForeground(scheme).opacity(0.6))
                .frame(maxWidth: .infinity)
                .accessibilityLabel(Text("Delete"))
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(NoopInk.foreground)
    }

    private var shortSession: Bool {
        guard let workout = model.activeWorkout else { return true }
        if workout.elapsed() >= 60 { return false }
        if workout.samples.isEmpty == false { return false }
        return model.gpsRecorder.distanceM < 100
    }

    private static func elapsed(seconds: TimeInterval) -> String {
        ActiveWorkoutClock.clock(Int(seconds))
    }
}

// MARK: - Live-observing leaf (scroll-stutter isolation)

/// Additive readout for a connected standard fitness sensor (a footpod / bike speed-cadence sensor /
/// power meter) feeding RSC/CSC/CPS ALONGSIDE heart rate. Only the fields the sensor actually sent
/// render — each metric is dropped when its value is absent, and the WHOLE block (panel + entrance stagger)
/// is hidden when nothing is present (`live.hasSensorMetrics`), so a plain HR-only workout looks exactly
/// as before. Speed follows the exercise-distance preference; cadence stays per-minute and power in watts.
/// Tinted with the Effort world so it reads as part of the hero, not a competing accent. Nothing
/// here touches HR / zone / effort.
///
/// This is a standalone leaf that owns its OWN `@EnvironmentObject live` (the parent `LiveWorkoutView`
/// no longer observes `LiveState`), so an incoming sensor / R-R packet re-renders only this row, not the
/// HR hero / effort gauge / zone rail above. The gate, layout and `staggeredAppear(index: 5)` are
/// preserved verbatim (index bumped to 7 — 6 after the glanceable layout split TIME / HR / Effort / zone
/// into separate stagger slots, then 7 after the live distance/pace card #1195 took the slot before it),
/// so the rendered output matches the previous inline code.
private struct SensorRowIfPresent: View {
    @EnvironmentObject private var live: LiveState
    @Environment(\.colorScheme) private var scheme
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(UnitPrefs.distanceSystemKey) private var distanceSystemRaw = ""
    private var distanceUnitSystem: UnitSystem {
        UnitPrefs.resolveDistance(
            system: UnitSystem(rawValue: unitSystemRaw) ?? .metric,
            override: distanceSystemRaw)
    }

    var body: some View {
        if live.hasSensorMetrics {
            let speed = UnitFormatter.speedFromKilometersPerHour(
                live.sensorSpeedKmh, system: distanceUnitSystem)
            let cadence = LiveState.formatCadence(live.sensorCadence)
            let power = LiveState.formatPowerWatts(live.sensorPowerWatts)
            HStack(spacing: 8) {
                if let speed { stat("Speed", speed) }
                if let cadence { stat("Cadence", "\(cadence)") }
                if let power { stat("Power", "\(power)") }
            }
        }
    }

    /// Compact sensor value used inside this leaf's shared panel, keeping its high-frequency updates
    /// isolated from the rest of the workout screen.
    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(StrandFont.number(28))
                .foregroundStyle(NoopInk.onForeground(scheme))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(StrandFont.footnote)
                .foregroundStyle(NoopInk.onForeground(scheme).opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Live GPS distance + average pace on the active-workout screen, for distance sports (#1195). The main
/// gap this closes: the recorder already computes and publishes `distanceM` / `paceSecPerKm` on every
/// accepted fix, but they were only ever shown in the post-workout detail view — never live.
///
/// A standalone leaf that owns its OWN `@ObservedObject` on the recorder (the parent `LiveWorkoutView`
/// does not observe it), so a GPS fix re-renders only this card — not the HR hero / effort gauge above,
/// the same scroll-stutter isolation as `SensorRowIfPresent`. Self-gates to nothing until the first
/// accepted fix, so a denied-permission or GPS-less (Mac) session shows no empty card. Mirrors Android's
/// gated distance/pace row in `LiveWorkoutScreen`.
private struct DistancePaceRowIfPresent: View {
    @ObservedObject var recorder: GpsWorkoutRecorder
    @Environment(\.colorScheme) private var scheme
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(UnitPrefs.distanceSystemKey) private var distanceSystemRaw = ""
    private var distanceUnitSystem: UnitSystem {
        UnitPrefs.resolveDistance(
            system: UnitSystem(rawValue: unitSystemRaw) ?? .metric,
            override: distanceSystemRaw)
    }

    var body: some View {
        // `isRecording` is essential, not just `pointCount > 0`: the recorder is a single long-lived
        // object and `stop()` leaves `pointCount`/`distanceM` intact (only `start()` resets them, and it
        // runs solely for distance sports). Without the `isRecording` guard a non-GPS workout started
        // after a GPS one would show the previous session's stale distance. Together they mean "a GPS
        // recording is live AND has at least one accepted fix" — the Android `gpsEnabled && track` twin.
        if recorder.isRecording, recorder.pointCount > 0 {
            HStack(spacing: 8) {
                stat(String(localized: "Distance"),
                     UnitFormatter.distanceFromMeters(recorder.distanceM, system: distanceUnitSystem))
                stat(String(localized: "Pace"),
                     UnitFormatter.paceFromSecPerKm(recorder.paceSecPerKm, system: distanceUnitSystem))
            }
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(StrandFont.number(40))
                .foregroundStyle(NoopInk.onForeground(scheme))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(title)
                .font(StrandFont.footnote)
                .foregroundStyle(NoopInk.onForeground(scheme).opacity(0.6))
        }
        .frame(maxWidth: .infinity)
    }
}
