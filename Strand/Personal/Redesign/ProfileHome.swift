import SwiftUI
import StrandDesign

/// Profile tab. Identity and the connections that already exist. Settings keeps HealthKit,
/// backup, and the rest of the controls one tap away.
struct ProfileHome: View {
    @EnvironmentObject private var profile: ProfileStore
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var fitness = FitnessSync.shared
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                NoopStatStrip(items: [
                    ("Weight", weightLine),
                    ("Height", heightLine),
                    ("Age", "\(profile.age)"),
                ])
                .padding(.top, 8)
                NoopSectionHeader(title: "Body")
                    .padding(.top, 32)
                NoopGroup {
                    NoopNavRow(symbol: "scalemass", title: "Weight", value: weightLine)
                }
                NoopSectionHeader(title: "Connections")
                    .padding(.top, 32)
                NoopGroup {
                    NavigationLink { AppleHealthView() } label: {
                        NoopNavRow(symbol: "heart", title: "Apple Health")
                    }
                    .buttonStyle(.plain)
                    NoopHairline().padding(.leading, 16)
                    NavigationLink { CoachView() } label: {
                        NoopNavRow(symbol: "text.bubble", title: "Grok bot", caption: fitness.status)
                    }
                    .buttonStyle(.plain)
                    NoopHairline().padding(.leading, 16)
                    NavigationLink { ProfileWatchSetup() } label: {
                        NoopNavRow(symbol: "applewatch", title: "Watch")
                    }
                    .buttonStyle(.plain)
                }
                NoopSectionHeader(title: "Preferences")
                    .padding(.top, 32)
                NoopGroup {
                    HStack {
                        Text("Units")
                            .font(.system(size: 17))
                        Spacer()
                        Picker("Units", selection: $unitSystemRaw) {
                            Text("kg").tag(UnitSystem.metric.rawValue)
                            Text("lb").tag(UnitSystem.imperial.rawValue)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 120)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                }
                NoopSectionHeader(title: "More")
                    .padding(.top, 32)
                NoopGroup {
                    NavigationLink { SettingsView() } label: {
                        NoopNavRow(symbol: "gearshape", title: "Settings")
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background(NoopInk.canvas(scheme).ignoresSafeArea())
        .navigationTitle("Profile")
    }

    private var imperial: Bool { (UnitSystem(rawValue: unitSystemRaw) ?? .metric) == .imperial }

    private var weightLine: String {
        let kg = profile.weightKg
        guard kg > 0 else { return "–" }
        return imperial ? "\(Int((kg * 2.20462).rounded())) lb" : String(format: "%.1f kg", kg)
    }

    private var heightLine: String {
        let cm = profile.heightCm
        guard cm > 0 else { return "–" }
        if imperial {
            let inches = Int((cm / 2.54).rounded())
            return "\(inches / 12)′ \(inches % 12)″"
        }
        return "\(Int(cm.rounded())) cm"
    }
}

private struct ProfileWatchSetup: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View { AppleWatchSetupView(onClose: { dismiss() }) }
}
