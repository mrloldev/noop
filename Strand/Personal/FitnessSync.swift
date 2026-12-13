import Foundation
import Network
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// Finds the connector on the Mac and keeps it current. Reads go out as a snapshot.
// Writes come back and land in the same store the screens use.

@MainActor
final class FitnessSync: ObservableObject {
    static let shared = FitnessSync()

    @Published private(set) var status = "Looking for the connector on this Mac."
    @Published private(set) var publicURL = ""
    @Published private(set) var token = ""
    @Published private(set) var copied = false

    private var model: AppModel?
    private var browser: NWBrowser?
    private var endpoints: [NWEndpoint] = []
    private var base: URL?
    private var loop: Task<Void, Never>?
    private var cycling = false

    private init() {
        let saved = UserDefaults.standard.string(forKey: FitnessBridge.tokenKey) ?? ""
        if saved.isEmpty {
            token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            UserDefaults.standard.set(token, forKey: FitnessBridge.tokenKey)
        } else {
            token = saved
        }
    }

    func start(model: AppModel) {
        self.model = model
        guard loop == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: FitnessBridge.serviceType, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.map(\.endpoint)
            Task { @MainActor in self?.endpoints = found }
        }
        browser.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                Task { @MainActor in
                    self?.status = "Local Network is off for NOOP. Allow it in Settings, Privacy & Security, Local Network."
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.cycle()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    func kick() {
        Task { await cycle() }
    }

    func copySetup() {
        guard !publicURL.isEmpty else { return }
        let text = """
        Server URL
        \(publicURL)

        Header name
        Authorization

        Header value
        Bearer \(token)
        """
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        copied = true
    }

    private func cycle() async {
        guard !cycling, let model else { return }
        cycling = true
        defer { cycling = false }
        if base == nil {
            base = await resolve()
        }
        guard let syncURL = base else {
            if status.hasPrefix("Local Network") == false {
                status = "Looking for the connector on this Mac. Stay on the same Wi-Fi and allow Local Network if the phone asks."
            }
            return
        }
        if publicURL.isEmpty, let tunnel = await getTunnel(syncURL) {
            publicURL = tunnel
        }
        let applied = UserDefaults.standard.integer(forKey: FitnessBridge.appliedSeqKey)
        let snapshot = await makeSnapshot(model)
        switch await post(syncURL, applied: applied, snapshot: snapshot) {
        case .unauthorized:
            status = "This phone’s token does not match the connector on the Mac."
        case .failed:
            base = nil
            if status.hasPrefix("Local Network") == false {
                status = "The connector on the Mac did not answer. Keep NOOP open on the same Wi-Fi."
            }
        case .ok(let response):
            if !response.url.isEmpty { publicURL = response.url }
            let pending = response.writes.filter { $0.seq > applied }
            if !pending.isEmpty {
                let alarm = FitnessBridge.apply(pending, defaults: .standard)
                if let alarm {
                    model.behavior.smartAlarmEnabled = alarm.enabled
                    model.behavior.smartAlarmMinutes = alarm.minutes
                    model.applySmartAlarm()
                }
                let caughtUp = pending.map(\.seq).max() ?? applied
                UserDefaults.standard.set(caughtUp, forKey: FitnessBridge.appliedSeqKey)
                let refreshed = await makeSnapshot(model)
                _ = await post(syncURL, applied: caughtUp, snapshot: refreshed)
            }
            status = publicURL.isEmpty
                ? "Connected to the Mac. The public address is not ready yet."
                : "Your bot can read this phone and update goals and routines."
        }
    }

    private func makeSnapshot(_ model: AppModel) async -> FitnessBridge.Snapshot {
        let rows = await model.repo.workoutRows(days: 14)
        let logged = rows.map {
            FitnessBridge.LoggedWorkout(startTs: $0.startTs, sport: $0.sport,
                                        durationS: $0.durationS, energyKcal: $0.energyKcal)
        }
        let today = model.repo.today
        let day = PersonalDay.todayKey()
        return FitnessBridge.snapshot(
            day: day,
            now: Date(),
            steps: FitnessLive.steps ?? today?.steps,
            sleepMinutes: FitnessLive.sleepMinutes ?? today?.totalSleepMin.map { Int($0.rounded()) },
            workouts: logged,
            profileKg: model.profile.weightKg,
            defaults: .standard)
    }

    private func resolve() async -> URL? {
        guard let endpoint = endpoints.first else { return nil }
        return await withCheckedContinuation { continuation in
            let once = Once()
            let connection = NWConnection(to: endpoint, using: .tcp)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let url = Self.syncURL(connection.currentPath?.remoteEndpoint)
                    connection.cancel()
                    once.resume(continuation, url)
                case .failed, .cancelled:
                    once.resume(continuation, nil)
                default:
                    break
                }
            }
            connection.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                connection.cancel()
                once.resume(continuation, nil)
            }
        }
    }

    private func getTunnel(_ syncURL: URL) async -> String? {
        guard var parts = URLComponents(url: syncURL, resolvingAgainstBaseURL: false) else { return nil }
        parts.path = "/tunnel"
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 4
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let body = try? JSONDecoder().decode(TunnelBody.self, from: data),
              !body.url.isEmpty else { return nil }
        return body.url
    }

    private func post(_ syncURL: URL, applied: Int, snapshot: FitnessBridge.Snapshot) async -> PostResult {
        var request = URLRequest(url: syncURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let payload = SyncBody(appliedSeq: applied, snapshot: snapshot)
        request.httpBody = try? JSONEncoder().encode(payload)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return .failed }
        if http.statusCode == 401 { return .unauthorized }
        guard http.statusCode == 200,
              let body = try? JSONDecoder().decode(SyncReply.self, from: data) else { return .failed }
        return .ok(body)
    }

    nonisolated private static func syncURL(_ endpoint: NWEndpoint?) -> URL? {
        guard case .hostPort(let host, let port) = endpoint else { return nil }
        let text: String
        switch host {
        case .ipv4(let address):
            text = "\(address)"
        case .name(let name, _):
            text = name
        case .ipv6:
            return nil
        @unknown default:
            return nil
        }
        return URL(string: "http://\(text):\(port.rawValue)/sync")
    }
}

private struct SyncBody: Encodable {
    var appliedSeq: Int
    var snapshot: FitnessBridge.Snapshot
}

private struct SyncReply: Decodable {
    var seq: Int
    var url: String
    var writes: [FitnessBridge.Write]
}

private struct TunnelBody: Decodable {
    var url: String
}

private enum PostResult {
    case ok(SyncReply)
    case unauthorized
    case failed
}

private final class Once: @unchecked Sendable {
    private var done = false
    func resume(_ continuation: CheckedContinuation<URL?, Never>, _ value: URL?) {
        guard !done else { return }
        done = true
        continuation.resume(returning: value)
    }
}
