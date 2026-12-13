import SwiftUI
#if canImport(UIKit)
import UIKit
import ImageIO
#endif

// Exercise demos come from the keyless ExerciseDB V1 catalog (oss.exercisedb.dev).
// GIFs are cached on device. No API key.

enum ExerciseMedia {
    struct Hit: Identifiable, Equatable {
        var id: String
        var name: String
        var muscle: String
        var gifURL: URL?
    }

    static func search(_ query: String) async -> [Hit] {
        await Catalog.shared.search(query)
    }

    static func resolve(name: String) async -> Hit? {
        await Catalog.shared.resolve(name: name)
    }

    static func gifData(for url: URL) async -> Data? {
        await Catalog.shared.gifData(for: url)
    }
}

struct ExerciseThumb: View {
    var name: String
    var url: URL? = nil
    var side: CGFloat = 48
    @State private var data: Data?
    @State private var playing = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button {
            if data != nil { playing = true }
        } label: {
            thumb
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Demo for \(name)")
        .sheet(isPresented: $playing) {
            VStack(spacing: 16) {
                Text(name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NoopInk.foreground)
                thumb
                    .frame(width: 220, height: 220)
                Text("AscendAPI")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(NoopInk.tertiary)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(NoopInk.canvas(scheme).ignoresSafeArea())
            #if os(iOS)
            .presentationDetents([.medium])
            #endif
        }
        .task(id: url?.absoluteString ?? name) { await load() }
    }

    @ViewBuilder private var thumb: some View {
        Group {
            if let data {
                AnimatedGIF(data: data)
            } else {
                Image(systemName: "dumbbell")
                    .font(.system(size: side * 0.4, weight: .regular))
                    .foregroundStyle(NoopInk.foreground)
            }
        }
        .frame(width: side, height: side)
        .background(NoopInk.subtle(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .saturation(0)
    }

    private func load() async {
        let resolved: URL?
        if let url {
            resolved = url
        } else {
            resolved = await ExerciseMedia.resolve(name: name)?.gifURL
        }
        guard let resolved else { return }
        data = await ExerciseMedia.gifData(for: resolved)
    }
}

struct AnimatedGIF: View {
    let data: Data

    var body: some View {
        #if canImport(UIKit)
        GIFFrameView(data: data)
        #else
        Image(systemName: "dumbbell")
        #endif
    }
}

#if canImport(UIKit)
private struct GIFFrameView: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.image = GIFDecode.image(data)
        return view
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        uiView.image = GIFDecode.image(data)
    }
}

private enum GIFDecode {
    static func image(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else {
            guard let frame = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
            return UIImage(cgImage: frame)
        }
        var frames: [UIImage] = []
        var duration = 0.0
        for index in 0..<count {
            guard let frame = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            duration += delay(source, index: index)
            frames.append(UIImage(cgImage: frame))
        }
        guard !frames.isEmpty else { return nil }
        return UIImage.animatedImage(with: frames, duration: max(duration, 0.1))
    }

    private static func delay(_ source: CGImageSource, index: Int) -> Double {
        let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let unclamped = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double
        let clamped = gif?[kCGImagePropertyGIFDelayTime] as? Double
        let value = unclamped ?? clamped ?? 0.1
        return value < 0.02 ? 0.1 : value
    }
}
#endif

private actor Catalog {
    static let shared = Catalog()

    private var names: [String: ExerciseMedia.Hit] = [:]

    func search(_ query: String) async -> [ExerciseMedia.Hit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        let rows = await pages(named: trimmed, limit: 4)
        return rows.sorted { lhs, rhs in
            let left = Self.score(query: trimmed, name: lhs.name)
            let right = Self.score(query: trimmed, name: rhs.name)
            if left == right { return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending }
            return left > right
        }
    }

    func resolve(name: String) async -> ExerciseMedia.Hit? {
        let key = Self.tokens(name).joined(separator: " ")
        guard !key.isEmpty else { return nil }
        if let hit = names[key] { return hit }
        let rows = await pages(named: name, limit: 2)
        guard let best = rows.max(by: { Self.score(query: name, name: $0.name) < Self.score(query: name, name: $1.name) }),
              Self.score(query: name, name: best.name) >= 400 else { return nil }
        names[key] = best
        return best
    }

    func gifData(for url: URL) async -> Data? {
        guard url.scheme == "https", url.host == "static.exercisedb.dev" else { return nil }
        let file = Self.cacheDirectory.appendingPathComponent(url.lastPathComponent)
        if let cached = try? Data(contentsOf: file), !cached.isEmpty { return cached }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              !data.isEmpty else { return nil }
        try? FileManager.default.createDirectory(at: Self.cacheDirectory, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return data
    }

    private func pages(named query: String, limit: Int) async -> [ExerciseMedia.Hit] {
        var after: String?
        var seen = Set<String>()
        var hits: [ExerciseMedia.Hit] = []
        for _ in 0..<limit {
            guard let page = await fetch(query: query, after: after) else { break }
            for row in page.rows where seen.insert(row.id).inserted {
                hits.append(row)
            }
            guard let next = page.next, next != after, page.more else { break }
            after = next
        }
        return hits
    }

    private func fetch(query: String, after: String?) async -> (rows: [ExerciseMedia.Hit], next: String?, more: Bool)? {
        var parts = URLComponents(string: "https://oss.exercisedb.dev/api/v1/exercises")
        var items = [URLQueryItem(name: "name", value: query)]
        if let after { items.append(URLQueryItem(name: "after", value: after)) }
        parts?.queryItems = items
        guard let url = parts?.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let page = try? JSONDecoder().decode(Page.self, from: data) else { return nil }
        let rows = page.data.map { row in
            ExerciseMedia.Hit(id: row.exerciseId, name: row.name,
                              muscle: row.targetMuscles?.first ?? "",
                              gifURL: Self.gifURL(row.gifUrl))
        }
        return (rows, page.meta?.nextCursor, page.meta?.hasNextPage == true)
    }

    private static func gifURL(_ string: String) -> URL? {
        guard let url = URL(string: string), url.scheme == "https", url.host == "static.exercisedb.dev" else { return nil }
        return url
    }

    private static var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("exercise-gifs", isDirectory: true)
    }

    static func tokens(_ text: String) -> [String] {
        text.lowercased()
            .replacingOccurrences(of: "-", with: " ")
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    static func score(query: String, name: String) -> Int {
        let wanted = tokens(query)
        let found = tokens(name)
        guard !wanted.isEmpty, !found.isEmpty else { return 0 }
        if found == wanted { return 1_000 }
        if found.starts(with: wanted) { return 800 }
        if wanted.allSatisfy({ found.contains($0) }) { return 600 - found.count }
        let overlap = wanted.filter { found.contains($0) }.count
        guard overlap > 0 else { return 0 }
        return overlap * 40
    }

    private struct Page: Decodable {
        var data: [Row]
        var meta: Meta?
        struct Meta: Decodable {
            var nextCursor: String?
            var hasNextPage: Bool?
        }
        struct Row: Decodable {
            var exerciseId: String
            var name: String
            var gifUrl: String
            var targetMuscles: [String]?
        }
    }
}
