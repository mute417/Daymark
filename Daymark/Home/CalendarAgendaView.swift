import SwiftUI

/// The day number refers to the date on the countdown's clock. A Tokyo
/// birthday on the 9th stays on the 9th when viewed from another time zone.
struct CountdownMonth {
    struct Occurrence: Identifiable {
        let event: CountdownEvent
        let date: Date
        var id: UUID { event.id }
    }

    let start: Date
    let leadingSpaces: Int
    let dayCount: Int
    let weekdaySymbols: [String]
    let byDay: [Int: [Occurrence]]

    init(containing selection: Date, calendar: Calendar, events: [CountdownEvent], now: Date = .now) {
        start = calendar.dateInterval(of: .month, for: selection)?.start ?? selection
        leadingSpaces = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        dayCount = calendar.range(of: .day, in: .month, for: start)?.count ?? 31
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let offset = calendar.firstWeekday - 1
        weekdaySymbols = Array(symbols.dropFirst(offset)) + Array(symbols.prefix(offset))

        var result: [Int: [Occurrence]] = [:]
        let parts = calendar.dateComponents([.era, .year, .month, .day], from: start)
        for event in events where !event.isMemory(at: now) {
            var clock = calendar
            clock.timeZone = event.eventCalendar.timeZone
            guard let first = clock.date(from: parts),
                  let interval = clock.dateInterval(of: .month, for: first) else { continue }
            var cursor = interval.start
            while cursor < interval.end {
                let target = event.occurrence(at: cursor)
                guard target >= cursor, target < interval.end else { break }
                let day = clock.component(.day, from: target)
                result[day, default: []].append(Occurrence(event: event, date: target))
                guard event.recurrence != "once",
                      let next = clock.dateInterval(of: .day, for: target)?.end,
                      next > cursor else { break }
                cursor = next
            }
        }
        byDay = result.mapValues { $0.sorted { $0.date < $1.date } }
    }
}

struct CalendarAgendaView: View {
    let events: [CountdownEvent]
    let open: (CountdownEvent) -> Void
    @Environment(\.calendar) private var calendar
    @State private var selected = Date()
    @State private var jump = false

    var body: some View {
        let month = CountdownMonth(containing: selected, calendar: calendar, events: events)
        let day = calendar.component(.day, from: selected)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(spacing: 10) {
                    header
                    grid(month, selectedDay: day)
                }
                .padding(.horizontal, 10).padding(.vertical, 12)
                .background(Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { gesture in
                    let delta = gesture.translation
                    if abs(delta.width) > abs(delta.height) * 2 { move(delta.width < 0 ? 1 : -1) }
                })
                agenda(month.byDay[day] ?? [])
            }
            .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 96)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
        }
        .daymarkCanvas()
        .navigationTitle("Calendar")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Today") { selected = Date() }.accessibilityIdentifier("calendar.today")
            }
        }
        .sheet(isPresented: $jump) {
            NavigationStack {
                DatePicker("Jump to date", selection: $selected, displayedComponents: .date)
                    .datePickerStyle(.wheel).labelsHidden()
                    .navigationTitle("Jump to Date")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { jump = false } }
                    }
            }
            .presentationDetents([.medium])
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button { jump = true } label: {
                HStack(spacing: 5) {
                    Text(selected, format: .dateTime.month(.wide).year())
                        .font(.title3.weight(.bold)).foregroundStyle(.primary)
                        .lineLimit(2).minimumScaleFactor(0.75)
                    Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
                }
                .padding(.leading, 7)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 2)
            Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .accessibilityLabel("Previous month").accessibilityIdentifier("calendar.previous")
            Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .accessibilityLabel("Next month").accessibilityIdentifier("calendar.next")
        }
    }

    private func move(_ amount: Int) {
        if let date = calendar.date(byAdding: .month, value: amount, to: selected) { selected = date }
    }

    private func grid(_ month: CountdownMonth, selectedDay: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 0), count: 7), spacing: 4) {
            ForEach(-7..<0, id: \.self) { index in
                Text(month.weekdaySymbols[index + 7]).font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary).padding(.bottom, 4).accessibilityHidden(true)
            }
            ForEach((-7 - month.leadingSpaces)..<(-7), id: \.self) { _ in Color.clear.frame(height: 1) }
            ForEach(1...month.dayCount, id: \.self) { day in
                if let date = calendar.date(byAdding: .day, value: day - 1, to: month.start) {
                    cell(date, day: day, isSelected: day == selectedDay, entries: month.byDay[day] ?? [])
                }
            }
        }
    }

    private func cell(_ date: Date, day: Int, isSelected: Bool, entries: [CountdownMonth.Occurrence]) -> some View {
        let today = calendar.isDateInToday(date)
        return Button { selected = date } label: {
            VStack(spacing: 3) {
                Text(day.formatted())
                    .font(.body.weight(today || isSelected ? .bold : .regular))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                    .foregroundStyle(isSelected ? Color.white : today ? .accentColor : .primary)
                    .frame(maxWidth: 35, minHeight: 32)
                    .background {
                        if isSelected {
                            Circle().fill(LinearGradient(colors: [Color(hex: "5489FC"), Color(hex: "5347D7")],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                        } else if today { Circle().strokeBorder(Color.accentColor, lineWidth: 1.3) }
                    }
                HStack(spacing: 3) {
                    ForEach(entries.prefix(3)) { item in
                        Circle().fill(item.event.palette.first ?? .accentColor).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
        .accessibilityValue(entries.isEmpty ? "No countdowns" : "\(entries.count) countdowns")
        .accessibilityIdentifier(entries.isEmpty ? "calendar.day.\(day)" : "calendar.marked.\(day)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private func agenda(_ entries: [CountdownMonth.Occurrence]) -> some View {
        Text(selected, format: .dateTime.weekday(.wide).month(.abbreviated).day())
            .font(.headline).padding(.leading, 4)
        if entries.isEmpty {
            Label("No countdowns on this date", systemImage: "calendar")
                .font(.subheadline).foregroundStyle(.secondary).detailPanel()
            if let event = events.filter({ !$0.isArchived && $0.isUpcoming(at: .now) })
                .min(by: { $0.occurrence(at: .now) < $1.occurrence(at: .now) }) {
                let target = event.occurrence(at: .now)
                Button {
                    var clock = calendar
                    clock.timeZone = event.eventCalendar.timeZone
                    selected = calendar.date(from: clock.dateComponents([.era, .year, .month, .day], from: target)) ?? target
                } label: {
                    Label("Jump to \(event.shortDate(at: .now, template: "MMMd")) · \(event.title)",
                          systemImage: "arrow.turn.down.right").font(.subheadline.weight(.medium))
                }
                .accessibilityIdentifier("calendar.upcoming")
            }
        } else {
            ForEach(entries) { entry in
                Button { open(entry.event) } label: {
                    HStack(spacing: 12) {
                        Capsule().fill(entry.event.palette.first ?? .accentColor).frame(width: 5, height: 43)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.event.title).font(.headline).multilineTextAlignment(.leading)
                            Text(subtitle(entry)).font(.subheadline).foregroundStyle(.secondary)
                                .lineLimit(2).multilineTextAlignment(.leading)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                    }
                    .detailPanel()
                }
                .buttonStyle(.plain).accessibilityIdentifier("calendar.countdown")
            }
        }
    }

    private func subtitle(_ entry: CountdownMonth.Occurrence) -> String {
        let format = DateFormatter()
        format.timeZone = entry.event.eventCalendar.timeZone
        format.setLocalizedDateFormatFromTemplate("jmmz")
        let time = entry.event.allDay ? "All day" : format.string(from: entry.date)
        return [time, entry.event.location].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
