import SwiftData
import SwiftUI
import UniformTypeIdentifiers

private enum ImportSheet: Equatable, Identifiable {
    case calendar, email, notes, document(URL), exportCalendar, exportBackup

    var id: String {
        switch self {
        case .calendar: "Calendar"
        case .email: "Email confirmation"
        case .notes: "Notes & Reminders"
        case .document(let url): url.lastPathComponent
        case .exportCalendar: "Export calendar"
        case .exportBackup: "Create backup"
        }
    }
}

@MainActor
struct ImportHubView: View {
    let unlockedIDs: Set<UUID>
    let onDraft: (CountdownEvent) -> Void
    @Query(sort: \CountdownEvent.targetDate) private var events: [CountdownEvent]
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sheet: ImportSheet?
    @State private var pendingDate: ImportedDate?
    @State private var chooseFile = false
    @State private var restoreOnly = false
    @State private var fileError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Import from").font(.title2.bold())
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                             count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
                        card("Calendar", "Next 12 months", "calendar", .pink) { sheet = .calendar }
                        card("Email", "Paste a confirmation", "envelope.fill", .blue) { sheet = .email }
                        card("Documents", "PDF, ICS or text", "doc.text.fill", .purple) {
                            restoreOnly = false
                            chooseFile = true
                        }
                        card("Notes", "Text or Reminders", "checklist", .orange) { sheet = .notes }
                    }
                }
                group("Try an example") {
                    row("Japan Autumn Trip", "photo", .pink) {
                        onDraft(ExampleCountdown.japanTrip())
                    }
                    Divider()
                    row("Flight MH70 to Tokyo", "airplane", .pink) {
                        let date = Calendar.current.date(byAdding: .day, value: 42, to: .now) ?? .now
                        let draft = CountdownEvent(title: "Flight MH70 to Tokyo", targetDate: date)
                        draft.location = "Narita International Airport"
                        draft.shortLabel = "Tokyo"
                        draft.timeZoneID = "Asia/Tokyo"
                        onDraft(draft)
                    }
                    Divider()
                    row("Music Festival Weekend", "music.note", .purple) {
                        let date = Calendar.current.date(byAdding: .day, value: 18, to: .now) ?? .now
                        onDraft(CountdownEvent(title: "Music Festival Weekend", targetDate: date))
                    }
                }
                group("Backup & export") {
                    row("Export calendar (.ics)", "calendar.badge.plus", .teal) { sheet = .exportCalendar }
                    Divider()
                    row("Create backup (.json)", "square.and.arrow.up", .blue) { sheet = .exportBackup }
                    Divider()
                    row("Restore backup", "arrow.counterclockwise", .indigo) {
                        restoreOnly = true
                        chooseFile = true
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 86)
            .frame(maxWidth: 660)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Import")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $chooseFile,
                      allowedContentTypes: restoreOnly ? [.json] : [.pdf, .daymarkICS, .plainText, .json]) { result in
            do { sheet = .document(try result.get()) }
            catch { fileError = error.localizedDescription }
        }
        .alert("Couldn’t open file", isPresented: Binding(
            get: { fileError != nil }, set: { if !$0 { fileError = nil } }
        )) { Button("OK") {} } message: { Text(fileError ?? "") }
        .sheet(item: $sheet, onDismiss: openDraft) { source in
            NavigationStack {
                Group {
                    if source == .exportCalendar || source == .exportBackup {
                        ExportForm(backup: source == .exportBackup, events: events, unlockedIDs: unlockedIDs)
                    } else {
                        DatePickerForm(source: source, unlockedIDs: unlockedIDs) { item in
                            pendingDate = item
                            sheet = nil
                        }
                    }
                }
                .navigationTitle(source.id)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { sheet = nil } }
                }
            }
        }
        .onChange(of: unlockedIDs) {
            if sheet == .exportBackup || sheet == .exportCalendar { sheet = nil }
        }
    }

    private func openDraft() {
        guard let item = pendingDate else { return }
        pendingDate = nil
        onDraft(item.draft())
    }

    private func card(_ title: String, _ detail: String, _ icon: String, _ tint: Color,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Image(systemName: icon).font(.title2).foregroundStyle(tint)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.caption.bold()).foregroundStyle(.secondary)
                }
                .padding(.bottom, 8)
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
            .padding(14)
            .background(tint.opacity(0.13).gradient, in: RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            VStack(spacing: 0, content: content)
                .padding(.horizontal, 16)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 18))
        }
    }

    private func row(_ title: String, _ icon: String, _ tint: Color,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 24).foregroundStyle(tint)
                Text(title).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

@MainActor
private struct ExportForm: View {
    let backup: Bool
    let events: [CountdownEvent]
    let unlockedIDs: Set<UUID>
    @State private var includeUnlocked = false

    var body: some View {
        let eligible = events.filter { backup || !$0.isArchived }
        let selected = eligible.filter { !$0.isPrivate || (includeUnlocked && unlockedIDs.contains($0.id)) }
        Form {
            Section {
                LabeledContent("Countdowns", value: selected.count.formatted())
                if eligible.contains(where: { $0.isPrivate && unlockedIDs.contains($0.id) }) {
                    Toggle("Include unlocked private events", isOn: $includeUnlocked)
                }
            } footer: {
                Text(backup
                     ? "Includes memories, notes, photos and alert settings. CloudKit shares stay with the original account."
                     : "Exports one date per active countdown, including notes and locations. Repeats and alerts stay in Daymark.")
            }
            if selected.isEmpty {
                Text("Add a countdown or unlock a private event to export it.").foregroundStyle(.secondary)
            } else {
                Section {
                    if backup {
                        ShareLink(item: DaymarkBackup(events: selected), preview: SharePreview("Daymark.json")) {
                            Label("Share JSON backup", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        ShareLink(item: CalendarFile(events: selected), preview: SharePreview("Daymark.ics")) {
                            Label("Share calendar file", systemImage: "square.and.arrow.up")
                        }
                    }
                } footer: {
                    Text("Locked events are excluded. Anyone with the file can read its contents.")
                }
            }
        }
    }
}

@MainActor
private struct DatePickerForm: View {
    let source: ImportSheet
    let unlockedIDs: Set<UUID>
    let select: (ImportedDate) -> Void
    @Environment(\.modelContext) private var context
    @State private var reminders = false
    @State private var text = ""
    @State private var search = ""
    @State private var results: [ImportedDate]?
    @State private var backup: DaymarkBackup?
    @State private var restoredCount: Int?
    @State private var failure: String?
    @State private var loading = false
    @FocusState private var editing: Bool

    private var acceptsText: Bool {
        source == .email || (source == .notes && !reminders)
    }

    var body: some View {
        Form {
            if source == .notes {
                Picker("Source", selection: $reminders) {
                    Text("Paste note").tag(false)
                    Text("Reminders").tag(true)
                }
                .pickerStyle(.segmented)
            }
            if acceptsText {
                Section {
                    TextField("Paste text with a date", text: $text, axis: .vertical)
                        .lineLimit(4...9)
                        .focused($editing)
                        .onChange(of: text) { results = nil; failure = nil }
                    Button("Find dates") {
                        editing = false
                        Task { await load() }
                    }
                    .disabled(loading || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    Text("Daymark looks for dates on this device. Choose one to review before saving.")
                }
            }
            if loading { ProgressView("Finding dates…") }
            if let failure { Text(failure).foregroundStyle(.secondary) }
            if let backup { restoreSection(backup) }
            if let results { choices(results) }
        }
        .task(id: reminders) {
            results = nil
            failure = nil
            search = ""
            loading = false
            if !acceptsText { await load() }
        }
    }

    @ViewBuilder
    private func choices(_ dates: [ImportedDate]) -> some View {
        if dates.isEmpty {
            Text(reminders ? "No incomplete reminders with due dates." : "No dates found.")
                .foregroundStyle(.secondary)
        } else {
            Section("Choose a date to review") {
                if dates.count > 8 {
                    TextField("Search by title or location", text: $search)
                }
                ForEach(dates.filter {
                    search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)
                        || $0.location.localizedCaseInsensitiveContains(search)
                }) { item in
                    Button { select(item) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.headline).lineLimit(2)
                                Text(item.date, format: Date.FormatStyle(
                                    date: .abbreviated, time: item.allDay ? .omitted : .shortened, timeZone: item.zone
                                ))
                                .foregroundStyle(.secondary)
                                if !item.location.isEmpty {
                                    Text(item.location).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func restoreSection(_ backup: DaymarkBackup) -> some View {
        if let restoredCount {
            Label(restoredCount == 1 ? "Restored 1 new countdown" : "Restored \(restoredCount) new countdowns",
                  systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text("Any existing countdowns were skipped.")
        } else {
            Section {
                LabeledContent("Countdowns in backup", value: backup.count.formatted())
                Button("Restore missing countdowns") {
                    do {
                        failure = nil
                        let count = try backup.restore(in: context, excluding: unlockedIDs)
                        restoredCount = count
                        if count > 0 { NotificationCenter.default.post(name: .daymarkEventsChanged, object: nil) }
                    } catch {
                        failure = error.localizedDescription
                    }
                }
                .disabled(backup.count == 0)
            } footer: {
                Text("Adds events and their reminder settings. Existing events stay unchanged. Restored items aren’t shared via iCloud.")
            }
        }
    }

    @MainActor
    private func load() async {
        failure = nil
        loading = true
        defer { if !Task.isCancelled { loading = false } }
        let requestedText = text
        do {
            let data: DateSources.Document
            switch source {
            case .calendar:
                data = .dates(try await DateSources.calendar())
            case .notes where reminders:
                data = .dates(try await DateSources.reminders())
            case .email, .notes:
                data = .dates(try await DateSources.detect(in: requestedText))
                guard acceptsText, requestedText == text else { return }
            case .document(let url):
                data = try await DateSources.document(at: url)
            case .exportCalendar, .exportBackup:
                return
            }
            guard !Task.isCancelled else { return }
            switch data {
            case .dates(let dates): results = dates
            case .backup(let file): backup = file
            }
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}
