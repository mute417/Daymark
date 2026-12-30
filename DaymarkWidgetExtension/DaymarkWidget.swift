import SwiftUI
import WidgetKit

@main
struct DaymarkWidget: Widget {
    private var families: [WidgetFamily] {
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
        StaticConfiguration(kind: "Daymark", provider: DaymarkProvider()) { entry in
            CountdownWidgetView(entry: entry)
        }
        .configurationDisplayName("Next countdown")
        .description("Follow your soonest public countdown and see what comes next.")
        .supportedFamilies(families)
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
                    Text("\(item.days) \(item.unit)").font(.subheadline)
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
                Text(item.isToday ? "Today" : String(item.days))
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
            ProgressView(value: item.progress).tint(foreground)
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
