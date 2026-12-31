import SwiftUI
import WidgetKit
import AppIntents

@main
struct DaymarkWidgets: WidgetBundle {
    var body: some Widget {
        DaymarkWidget()
        CustomCountdownWidget()
    }
}

struct DaymarkWidget: Widget {
    static var families: [WidgetFamily] {
        var result: [WidgetFamily] = [
            .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge,
            .accessoryInline, .accessoryCircular, .accessoryRectangular
        ]
        #if compiler(>=6.3)
        // Xcode 26.4 also ships a 6.3 compiler but predates the iOS 27 SDK.
        #if compiler(>=6.4)
        if #available(iOSApplicationExtension 27.0, *) {
            result.append(.systemExtraLargePortrait)
        }
        #endif
        #endif
        return result
    }

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Daymark", intent: DaymarkConfiguration.self, provider: DaymarkProvider()) { entry in
            CountdownWidgetView(entry: entry)
        }
        .configurationDisplayName("Daymark Countdown")
        .description("Follow your next countdown or paste one from Daymark Settings into Edit Widget.")
        .supportedFamilies(Self.families)
    }
}

private struct CountdownWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: DaymarkEntry

    private var foreground: Color {
        showsBackground && renderingMode == .fullColor ? .white : .primary
    }

    var body: some View {
        Group {
            if let item = entry.items.first {
                content(for: item)
            } else {
                empty
            }
        }
        .foregroundStyle(foreground)
        .widgetURL(entry.items.first?.url)
        .containerBackground(for: .widget) {
            let colors = entry.items.first?.colors ?? [Color(hex: "334155"), Color(hex: "0F172A")]
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(Color.black.opacity(0.14))
        }
    }

    @ViewBuilder private var empty: some View {
        switch family {
        case .accessoryInline:
            Label("Daymark", systemImage: "calendar")
        case .accessoryCircular:
            Image(systemName: "calendar.badge.plus").font(.title)
        default:
            VStack(alignment: .leading, spacing: 4) {
                Label("Daymark", systemImage: "calendar").font(.headline)
                Text(entry.message).font(.caption).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func content(for item: WidgetCountdown) -> some View {
        switch family {
        case .accessoryInline:
            Text("\(item.compactValue) · \(item.compactTitle)")
        case .accessoryCircular:
            Gauge(value: item.progress) {
                Image(systemName: item.symbol)
            } currentValueLabel: {
                Text(item.compactValue).monospacedDigit().minimumScaleFactor(0.45)
            }
            .gaugeStyle(.accessoryCircular)
            .accessibilityLabel(item.compactTitle)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(item.compactTitle).font(.headline).widgetAccentable()
                if let end = item.timerEnd {
                    Text(timerInterval: entry.date...end, countsDown: true).monospacedDigit()
                } else if item.isToday {
                    Text("Today").font(.subheadline)
                } else {
                    Text("\(abs(item.days)) \(item.unit)").font(.subheadline)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemSmall:
            small(item)
        case .systemMedium:
            HStack(spacing: 16) {
                number(item, size: 52)
                VStack(alignment: .leading, spacing: 5) {
                    Image(systemName: item.symbol)
                    Text(item.title).font(.headline).lineLimit(2)
                    Text(item.dateLabel).font(.subheadline).opacity(0.85)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        default:
            large(item)
        }
    }

    private func number(_ item: WidgetCountdown, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let end = item.timerEnd {
                Text(timerInterval: entry.date...end, countsDown: true)
                    .font(.system(size: size * 0.62, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("remaining").font(.subheadline.weight(.medium))
            } else {
                Text(item.isToday ? "Today" : String(abs(item.days)))
                    .font(.system(size: size, weight: .bold, design: .rounded))
                    .monospacedDigit()
                if !item.isToday { Text(item.unit).font(.subheadline.weight(.medium)) }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.45)
        .widgetAccentable()
    }

    // StandBy and CarPlay both remove the background from a small widget.
    private func small(_ item: WidgetCountdown) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            number(item, size: showsBackground ? 42 : 50)
            Spacer(minLength: 1)
            Text(showsBackground ? item.title : item.compactTitle)
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
            if showsBackground {
                Text(item.dateLabel).font(.caption).opacity(0.85).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func large(_ item: WidgetCountdown) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                number(item, size: 60)
                Spacer(minLength: 8)
                Image(systemName: item.symbol).font(.title).opacity(0.75)
            }
            Text(item.title).font(.title2.bold()).lineLimit(2).minimumScaleFactor(0.7)
            Text(item.dateLabel).font(.subheadline).opacity(0.85)
            if !item.manual { ProgressView(value: item.progress).tint(foreground) }
            Spacer(minLength: 4)
            ForEach(entry.items.dropFirst()) { other in
                if let url = other.url {
                    Link(destination: url) {
                        HStack(spacing: 8) {
                            Image(systemName: other.symbol).frame(width: 20)
                            Text(other.title)
                            Spacer(minLength: 4)
                            Text(other.compactValue).monospacedDigit().bold()
                        }
                        .font(.subheadline)
                        .lineLimit(1)
                    }
                }
            }
        }
    }
}

/// A manually configured widget is available even to signers that can install
/// extensions but cannot provision a shared App Group.
struct CustomDateIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Custom Countdown"
    static var description = IntentDescription("Pick a title and day for this widget.")
    @Parameter(title: "Title") var name: String?
    @Parameter(title: "Date") var target: Date?
}

struct CustomDateProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> DaymarkEntry {
        let date = Date()
        return entry(name: "My birthday", target: date.addingTimeInterval(12 * 86400), now: date)
    }

    func snapshot(for configuration: CustomDateIntent, in context: Context) async -> DaymarkEntry {
        if context.isPreview { return placeholder(in: context) }
        return entry(name: configuration.name, target: configuration.target, now: .now)
    }

    func timeline(for configuration: CustomDateIntent, in context: Context) async -> Timeline<DaymarkEntry> {
        let now = Date()
        let item = entry(name: configuration.name, target: configuration.target, now: now)
        let next = Calendar.current.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(3600)
        return Timeline(entries: [item], policy: .after(next))
    }

    private func entry(name: String?, target: Date?, now: Date) -> DaymarkEntry {
        guard let target else {
            return DaymarkEntry(date: now, items: [], message: "Touch and hold, then choose Edit Widget to set a date.")
        }
        let label = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let event = CountdownEvent(title: label.isEmpty ? "Countdown" : label, targetDate: target)
        event.createdAt = now
        return DaymarkEntry(date: now, items: [WidgetCountdown(event, at: now, manual: true)])
    }
}

struct CustomCountdownWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "DaymarkManual", intent: CustomDateIntent.self, provider: CustomDateProvider()) { entry in
            CountdownWidgetView(entry: entry)
        }
        .configurationDisplayName("Custom Countdown")
        .description("Choose a title and date directly in the widget. Works independently of the app.")
        .supportedFamilies(DaymarkWidget.families)
    }
}
