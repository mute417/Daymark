import SwiftUI

enum CardFormat {
    case bar, hero, tile
    var radius: CGFloat { self == .hero ? 24 : 20 }
    var minHeight: CGFloat {
        switch self {
        case .bar: 108
        case .hero: 186
        case .tile: 148
        }
    }
}

enum EventAction {
    case open, edit, pin, archive, directions, test
}

struct CountdownCard: View {
    let event: CountdownEvent
    let now: Date
    let format: CardFormat
    let locked: Bool
    let action: (EventAction) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: format.radius, style: .continuous)
    }

    var body: some View {
        if locked {
            lockedCard
        } else {
            unlockedCard
                .contextMenu {
                    if event.sharedOwner == nil {
                        Button("Edit", systemImage: "pencil") { action(.edit) }
                    }
                    if !event.isArchived {
                        Button(event.isPinned ? "Unpin" : "Pin as Hero",
                               systemImage: event.isPinned ? "pin.slash" : "pin") { action(.pin) }
                    }
                    Button(event.isArchived ? "Restore" : "Archive",
                           systemImage: event.isArchived ? "arrow.uturn.backward" : "archivebox") {
                        action(.archive)
                    }
                }
                .privacySensitive(event.isPrivate)
        }
    }

    // Never place event text or the underlying photograph in a locked view,
    // even when accessibility services inspect the view hierarchy.
    private var lockedCard: some View {
        Button { action(.open) } label: {
            VStack(spacing: 10) {
                Image(systemName: "lock.fill").font(.title2).opacity(0.75)
                Text("Tap to unlock with \(DeviceLock.methodName)")
                    .font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: format == .bar ? 140 : format.minHeight,
                   maxHeight: format == .tile ? .infinity : nil)
            .background {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    ZStack {
                        LinearGradient(colors: [Color(hex: "C8676F"), Color(hex: "622D42"), Color(hex: "281B2B")],
                                       startPoint: .top, endPoint: .bottom)
                        RadialGradient(colors: [Color(hex: "D4434A").opacity(0.8), .clear],
                                       center: UnitPoint(x: 0.28, y: 0.29),
                                       startRadius: 0, endRadius: width * 0.44)
                        RadialGradient(colors: [.black.opacity(0.7), .clear],
                                       center: UnitPoint(x: 0.8, y: 0.38),
                                       startRadius: 0, endRadius: width * 0.33)
                    }
                }
            }
            .clipShape(shape)
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Unlock private countdown with \(DeviceLock.methodName)")
        .accessibilityIdentifier("timeline.locked")
    }

    private var unlockedCard: some View {
        let reading = EventReading(event, at: now)
        return VStack(alignment: .leading, spacing: format == .bar ? 8 : 5) {
            Group {
                switch format {
                case .bar:
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                    layout {
                        title
                            .frame(maxWidth: .infinity, alignment: .leading)
                        number(reading, size: 32, alignment: .trailing)
                            .layoutPriority(1)
                    }
                case .hero:
                    Spacer(minLength: 2)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        digits(reading, size: 46)
                        unit(reading, font: .title3)
                    }
                    title
                case .tile:
                    number(reading, size: 30, alignment: .leading)
                    Spacer(minLength: 4)
                    title
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            chips
            if format == .bar {
                GeometryReader { proxy in
                    Capsule().fill(.black.opacity(0.23))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.white)
                                .frame(width: proxy.size.width * CGFloat(event.progress(at: now)))
                        }
                }
                .frame(height: 7)
                .allowsHitTesting(false)
            }
        }
        .padding(format == .tile ? 15 : 18)
        .frame(maxWidth: .infinity, minHeight: format.minHeight,
               maxHeight: format == .tile ? .infinity : nil, alignment: .leading)
        .foregroundStyle(.white)
        .background {
            Button { action(.open) } label: {
                EventBackdrop(event: event).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(event.title), \(reading.value) \(reading.unit), \(reading.date)")
            .accessibilityIdentifier("timeline.event")
            .accessibilityHint("Open countdown")
        }
        .clipShape(shape)
        .contentShape(shape)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if event.isPinned { Image(systemName: "pin.fill").font(.caption) }
                Text(event.title)
                    .font(format == .tile ? .headline : .title3.weight(.semibold))
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .minimumScaleFactor(0.85)
            }
            Text(event.shortDate(at: now, template: "MMMd"))
                .font(.subheadline)
                .opacity(0.81)
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
        }
        .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
    }

    private func number(_ reading: EventReading, size: CGFloat, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            digits(reading, size: size)
            unit(reading, font: .subheadline)
        }
    }

    private func digits(_ reading: EventReading, size: CGFloat) -> some View {
        Text(reading.value)
            .font(.system(size: size, weight: .bold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.52)
    }

    @ViewBuilder private func unit(_ reading: EventReading, font: Font) -> some View {
        if !reading.unit.isEmpty {
            Text(reading.unit.replacingOccurrences(of: "business", with: "biz"))
                .font(font.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private var chips: some View {
        let vertical = typeSize.isAccessibilitySize || (format == .tile && event.notificationsEnabled)
        let layout = vertical ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                              : AnyLayout(HStackLayout(spacing: 7))
        return layout {
            if event.notificationsEnabled {
                Button { action(.test) } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "bell.fill")
                        Text("\(event.reminderOffsets.count)")
                    }
                    .padding(.horizontal, 9)
                    .frame(minHeight: 25)
                    .background(.orange.opacity(0.38), in: Capsule())
                    .fixedSize()
                }
                .accessibilityLabel("Send a test alert, \(event.reminderOffsets.count) reminders")
            }
            if !event.location.isEmpty {
                Button { action(.directions) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "mappin")
                        Text(event.location).lineLimit(1)
                    }
                    .padding(.horizontal, 9)
                    .frame(minHeight: 25)
                    .background(.black.opacity(0.38), in: Capsule())
                }
                .accessibilityLabel("Maps for \(event.location)")
            }
        }
        .buttonStyle(.plain)
        .font(.caption.weight(.semibold))
    }
}

extension CountdownEvent {
    func shortDate(at now: Date, template: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = eventCalendar
        formatter.timeZone = eventCalendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: occurrence(at: now))
    }
}
