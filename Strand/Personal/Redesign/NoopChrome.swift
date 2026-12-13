import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// Shared chrome for the black-and-white redesign. Light is black on white.
// Dark inverts it. Hierarchy is weight, size, and opacity.

enum NoopInk {
    static let background = Color.primary.opacity(0) // placeholder; screens use canvas
    static func canvas(_ scheme: ColorScheme) -> Color { scheme == .dark ? .black : .white }
    static let foreground = Color.primary
    static func onForeground(_ scheme: ColorScheme) -> Color { scheme == .dark ? .black : .white }
    static let secondary = Color.primary.opacity(0.60)
    static let tertiary = Color.primary.opacity(0.35)
    static func subtle(_ scheme: ColorScheme) -> Color { Color.primary.opacity(scheme == .dark ? 0.08 : 0.04) }
    static func track(_ scheme: ColorScheme) -> Color { Color.primary.opacity(scheme == .dark ? 0.16 : 0.10) }
    static func border(_ scheme: ColorScheme) -> Color { Color.primary.opacity(scheme == .dark ? 0.18 : 0.12) }
}

enum NoopLine {
    static var hairline: CGFloat {
        #if canImport(UIKit)
        1 / UIScreen.main.scale
        #else
        1
        #endif
    }
}

struct NoopHairline: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Rectangle().fill(NoopInk.border(scheme)).frame(height: NoopLine.hairline)
    }
}

struct InkCard<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(NoopInk.border(scheme), lineWidth: NoopLine.hairline)
            )
    }
}

struct NoopSectionHeader: View {
    let title: String
    var trailing: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(NoopInk.secondary)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(NoopInk.secondary)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NoopInk.foreground)
            }
        }
        .padding(.bottom, 8)
    }
}

struct NoopPrimaryButton: View {
    let title: String
    var compact = false
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(enabled ? NoopInk.onForeground(scheme) : NoopInk.tertiary)
                .frame(maxWidth: .infinity)
                .frame(height: compact ? 36 : 52)
                .background(enabled ? NoopInk.foreground : NoopInk.track(scheme),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(NoopPressStyle())
    }
}

struct NoopOutlineButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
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
        .buttonStyle(NoopPressStyle())
    }
}

struct NoopIconButton: View {
    let systemName: String
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(NoopInk.foreground)
                .frame(width: 36, height: 36)
                .background(Circle().stroke(NoopInk.border(scheme), lineWidth: 1))
        }
        .buttonStyle(NoopPressStyle())
    }
}

private struct NoopPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct NoopRing: View {
    var progress: Double?
    var size: CGFloat = 88
    var stroke: CGFloat = 8
    var center: String
    var caption: String? = nil
    var label: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn: Double = 0

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(NoopInk.track(scheme), lineWidth: stroke)
                if let progress {
                    Circle()
                        .trim(from: 0, to: min(drawn, 1))
                        .stroke(NoopInk.foreground, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if progress > 1 {
                        Circle()
                            .trim(from: 0, to: min(drawn - 1, 1))
                            .stroke(NoopInk.foreground, style: StrokeStyle(lineWidth: stroke, lineCap: .round, dash: [4, 3]))
                            .rotationEffect(.degrees(-90))
                    }
                }
                VStack(spacing: 0) {
                    Text(center)
                        .font(.system(size: min(22, size * 0.24), weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(NoopInk.foreground)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    if let caption {
                        Text(caption)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(NoopInk.secondary)
                    }
                }
                .padding(stroke + 4)
            }
            .frame(width: size, height: size)
            .onAppear { animate(to: progress ?? 0) }
            .onChange(of: progress) { _, next in animate(to: next ?? 0) }
            if !label.isEmpty {
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(NoopInk.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func animate(to value: Double) {
        if reduceMotion {
            drawn = value
        } else {
            withAnimation(.easeOut(duration: 0.6)) { drawn = value }
        }
    }
}

struct NoopWeekStrip: View {
    let days: [Date]
    let selected: Date
    let hasData: (Date) -> Bool
    let onSelect: (Date) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.timeIntervalSince1970) { date in
                let future = date > Date() && !Calendar.current.isDateInToday(date)
                let on = Calendar.current.isDate(date, inSameDayAs: selected)
                let today = Calendar.current.isDateInToday(date)
                Button { if !future { onSelect(date) } } label: {
                    VStack(spacing: 4) {
                        Text(date.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 11, weight: .medium))
                            .tracking(0.2)
                            .foregroundStyle(future ? NoopInk.tertiary : NoopInk.secondary)
                        Text(date.formatted(.dateTime.day()))
                            .font(.system(size: 15, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(on ? NoopInk.onForeground(scheme) : (future ? NoopInk.tertiary : NoopInk.foreground))
                            .frame(width: 36, height: 36)
                            .background {
                                if on {
                                    Circle().fill(NoopInk.foreground)
                                } else if today {
                                    Circle().stroke(NoopInk.foreground, lineWidth: 1.5)
                                }
                            }
                        Circle()
                            .fill(hasData(date) && !future ? NoopInk.foreground : Color.clear)
                            .frame(width: 4, height: 4)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .disabled(future)
            }
        }
    }
}

struct NoopGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) { content() }
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(NoopInk.border(scheme), lineWidth: NoopLine.hairline)
            )
    }
}

struct NoopNavRow: View {
    let symbol: String
    let title: String
    var value: String? = nil
    var caption: String? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(NoopInk.foreground)
                .frame(width: 24)
            Text(title)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(NoopInk.foreground)
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(NoopInk.foreground)
            }
            if let caption {
                Text(caption)
                    .font(.system(size: 15))
                    .foregroundStyle(NoopInk.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(NoopInk.tertiary)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

struct NoopActivityRow: View {
    let symbol: String
    let title: String
    let subtitle: String
    let stat: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(NoopInk.foreground)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(NoopInk.subtle(scheme)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NoopInk.foreground)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 15))
                    .foregroundStyle(NoopInk.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(stat)
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(NoopInk.foreground)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(NoopInk.tertiary)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
    }
}

struct NoopEmptyState: View {
    let symbol: String
    let title: String
    var message: String? = nil

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(NoopInk.foreground)
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(NoopInk.foreground)
            if let message {
                Text(message)
                    .font(.system(size: 15))
                    .foregroundStyle(NoopInk.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 48)
    }
}

struct NoopStatStrip: View {
    let items: [(String, String)]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 {
                    Rectangle().fill(NoopInk.border(scheme)).frame(width: NoopLine.hairline, height: 36)
                }
                VStack(spacing: 2) {
                    Text(item.1)
                        .font(.system(size: 17, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(NoopInk.foreground)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(item.0)
                        .font(.system(size: 11, weight: .medium))
                        .tracking(0.2)
                        .foregroundStyle(NoopInk.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

enum NoopFormat {
    static func sleepClock(_ minutes: Int) -> String {
        String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    static func sleepWords(_ minutes: Int) -> String {
        "\(minutes / 60)h \(minutes % 60)m"
    }

    static func compactCount(_ value: Int) -> String {
        let n = Double(value)
        if value >= 10_000 { return String(format: "%.1fk", n / 1000).replacingOccurrences(of: ".0k", with: "k") }
        if value >= 1000 {
            let text = String(format: "%.1fk", n / 1000)
            return text.hasSuffix(".0k") ? String(format: "%.0fk", n / 1000) : text
        }
        return grouped(value)
    }

    static func grouped(_ value: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
