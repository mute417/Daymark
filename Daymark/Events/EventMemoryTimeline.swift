import SwiftUI
import SwiftData

private struct MemorySelection: Identifiable {
    let id = UUID()
    let entry: MemoryEntry?
}

struct EventMemoryTimeline: View {
    let event: CountdownEvent
    @State private var selection: MemorySelection?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Memory Timeline").font(.headline)
                Spacer()
                Button {
                    selection = MemorySelection(entry: nil)
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Add memory")
            }
            if event.memories.isEmpty {
                Text("Save a moment from this countdown with a date and a note.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 6)
            } else {
                let groups = grouped
                ForEach(groups.keys.sorted(by: >), id: \.self) { year in
                    Text(format(year, template: "y"))
                        .font(.subheadline.bold())
                        .foregroundStyle(.secondary)
                    let entries = groups[year] ?? []
                    ForEach(entries) { entry in
                        row(entry, isLast: entry.id == entries.last?.id)
                    }
                }
            }
            if event.isShared {
                Text("Only you can see your memory notes.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .detailPanel()
        .sheet(item: $selection) { request in
            MemoryEditor(event: event, entry: request.entry)
        }
    }

    private var grouped: [Date: [MemoryEntry]] {
        let calendar = event.eventCalendar
        return Dictionary(grouping: event.memories.sorted { $0.date > $1.date }) { entry in
            calendar.dateInterval(of: .year, for: entry.date)?.start ?? entry.date
        }
    }

    private func format(_ date: Date, template: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = event.eventCalendar
        formatter.timeZone = event.eventCalendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }

    private func row(_ entry: MemoryEntry, isLast: Bool) -> some View {
        Button {
            selection = MemorySelection(entry: entry)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 4) {
                    Circle()
                        .stroke(event.palette.first ?? .accentColor, lineWidth: 2)
                        .frame(width: 10, height: 10)
                        .padding(.top, 5)
                    if !isLast {
                        Rectangle().fill(.secondary.opacity(0.3)).frame(width: 1)
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(format(entry.date, template: "MMMd"))
                        .font(.subheadline.weight(.semibold))
                    Text(entry.text)
                        .font(.subheadline)
                        .lineLimit(4)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edit this memory")
    }
}

private struct MemoryEditor: View {
    let event: CountdownEvent
    let entry: MemoryEntry?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var text: String
    @State private var deleting = false
    @State private var showError = false

    init(event: CountdownEvent, entry: MemoryEntry?) {
        self.event = event
        self.entry = entry
        _date = State(initialValue: entry?.date ?? .now)
        _text = State(initialValue: entry?.text ?? "")
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Date", selection: $date, displayedComponents: .date)
                    .environment(\.calendar, event.eventCalendar)
                    .environment(\.timeZone, event.eventCalendar.timeZone)
                TextField("What happened?", text: $text, axis: .vertical)
                    .lineLimit(5...12)
                if let entry {
                    Button("Delete Memory", role: .destructive) { deleting = true }
                        .confirmationDialog("Delete this memory?", isPresented: $deleting, titleVisibility: .visible) {
                            Button("Delete Memory", role: .destructive) {
                                event.memories.removeAll { $0.id == entry.id }
                                context.delete(entry)
                                persist()
                            }
                            Button("Cancel", role: .cancel) {}
                        }
                }
            }
            .navigationTitle(entry == nil ? "New Memory" : "Edit Memory")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let entry {
                            entry.date = date
                            entry.text = trimmed
                        } else {
                            let memory = MemoryEntry(date: date, text: trimmed)
                            context.insert(memory)
                            event.memories.append(memory)
                        }
                        persist()
                    }
                    .disabled(trimmed.isEmpty)
                }
            }
            .alert("Couldn’t save memory", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Check your available storage and try again.")
            }
        }
    }

    private func persist() {
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            showError = true
        }
    }
}
