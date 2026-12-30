import SwiftUI

struct CalendarAgendaView: View {
    let events: [CountdownEvent]
    let unlockedIDs: Set<UUID>
    let open: (CountdownEvent) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { tick in
            let active = events.filter { !$0.isArchived }
            let visible = active.filter { !$0.isPrivate || unlockedIDs.contains($0.id) }
            let locked = active.filter { $0.isPrivate && !unlockedIDs.contains($0.id) }
            let sections = Dictionary(grouping: visible) { month(for: $0, at: tick.date) }
            if active.isEmpty {
                ContentUnavailableView("No active countdowns", systemImage: "calendar",
                                       description: Text("Tap + to add a date."))
            } else {
                List {
                    ForEach(sections.keys.sorted(), id: \.self) { key in
                        Section(key.formatted(.dateTime.month(.wide).year())) {
                            let rows = (sections[key] ?? []).sorted {
                                $0.occurrence(at: tick.date) < $1.occurrence(at: tick.date)
                            }
                            ForEach(rows) { event in
                                row(event, at: tick.date)
                            }
                        }
                    }
                    if !locked.isEmpty {
                        Section("Private") {
                            ForEach(locked) { event in
                                Button { open(event) } label: {
                                    Label("Unlock private countdown", systemImage: "lock.fill")
                                }
                            }
                        }
                    }
                }
                .contentMargins(.bottom, 86, for: .scrollContent)
            }
        }
        .navigationTitle("Calendar")
        .navigationBarTitleDisplayMode(.inline)
    }

    // Group using the day on the event's calendar in its own time zone.
    private func month(for event: CountdownEvent, at now: Date) -> Date {
        var calendar = Calendar.current
        calendar.timeZone = event.eventCalendar.timeZone
        let parts = calendar.dateComponents([.era, .year, .month], from: event.occurrence(at: now))
        return Calendar.current.date(from: parts) ?? event.occurrence(at: now)
    }

    private func row(_ event: CountdownEvent, at now: Date) -> some View {
        let reading = EventReading(event, at: now)
        return Button { open(event) } label: {
            HStack(spacing: 12) {
                Circle().fill(event.palette.first ?? Color.accentColor).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.title).font(.headline)
                    Text([event.shortDate(at: now, template: "MMMd"), event.location]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 2)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(reading.value)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                    if !reading.unit.isEmpty {
                        Text(reading.unit).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .privacySensitive(event.isPrivate)
    }
}
