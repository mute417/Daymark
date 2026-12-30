import SwiftUI
import PhotosUI
import ImageIO

/// Keep the editor independent of SwiftData autosave until the user taps Save.
private struct EventDraft {
    var title: String
    var shortLabel: String
    var notes: String
    var targetDate: Date
    var allDay: Bool
    var recurrence: String
    var timeZoneID: String
    var calendarSystem: String
    var businessDaysOnly: Bool
    var location: String
    var backgroundMode: String
    var accentHex: String
    var photoData: Data?
    var photoFocalX: Double
    var photoFocalY: Double
    var notificationsEnabled: Bool
    var reminderOffsets: Set<Int>
    var timeSensitive: Bool
    var isPrivate: Bool
    var isShared: Bool
    var isPinned: Bool

    init(_ event: CountdownEvent) {
        title = event.title
        shortLabel = event.shortLabel
        notes = event.notes
        targetDate = event.targetDate
        allDay = event.allDay
        recurrence = event.recurrence
        timeZoneID = event.timeZoneID
        calendarSystem = event.calendarSystem
        businessDaysOnly = event.businessDaysOnly
        location = event.location
        backgroundMode = event.backgroundMode
        accentHex = event.accentHex
        photoData = event.photoData
        photoFocalX = event.photoFocalX
        photoFocalY = event.photoFocalY
        notificationsEnabled = event.notificationsEnabled
        reminderOffsets = event.reminderOffsets.isEmpty ? [0] : Set(event.reminderOffsets)
        timeSensitive = event.timeSensitive
        isPrivate = event.isPrivate
        isShared = event.isShared
        isPinned = event.isPinned
    }

    var calendar: Calendar {
        CountdownEvent.calendar(system: calendarSystem, timeZoneID: timeZoneID)
    }

    var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (backgroundMode != "photo" || photoData != nil)
            && (!notificationsEnabled || !reminderOffsets.isEmpty)
            && !(isPrivate && isShared)
    }

    // Keep the wall time the user picked when switching time zones.
    mutating func setTimeZone(_ identifier: String) {
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = calendar.timeZone
        let wallTime = clock.dateComponents([.year, .month, .day, .hour, .minute], from: targetDate)
        timeZoneID = identifier
        clock.timeZone = calendar.timeZone
        targetDate = clock.date(from: wallTime) ?? targetDate
    }

    func apply(to event: CountdownEvent) {
        let rescheduled = targetDate != event.targetDate || allDay != event.allDay
            || recurrence != event.recurrence || timeZoneID != event.timeZoneID
            || calendarSystem != event.calendarSystem
        event.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        event.shortLabel = shortLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        event.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        event.targetDate = allDay ? calendar.startOfDay(for: targetDate)
            : (calendar.dateInterval(of: .minute, for: targetDate)?.start ?? targetDate)
        if event.isArchived && rescheduled { event.archivedDate = event.targetDate }
        event.allDay = allDay
        event.recurrence = recurrence
        event.timeZoneID = timeZoneID
        event.calendarSystem = calendarSystem
        event.businessDaysOnly = businessDaysOnly
        event.location = location.trimmingCharacters(in: .whitespacesAndNewlines)
        event.backgroundMode = backgroundMode
        event.accentHex = accentHex
        event.photoData = backgroundMode == "photo" ? photoData : nil
        event.photoFocalX = photoFocalX
        event.photoFocalY = photoFocalY
        event.notificationsEnabled = notificationsEnabled
        event.reminderOffsets = reminderOffsets.sorted()
        event.timeSensitive = timeSensitive
        event.isPrivate = isPrivate
        event.isShared = isShared
        event.isPinned = isPinned
    }
}

struct EventEditorView: View {
    let event: CountdownEvent
    let isNew: Bool
    let onSave: (CountdownEvent) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var draft: EventDraft
    @State private var selection: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var photoError = false

    init(event: CountdownEvent, isNew: Bool, onSave: @escaping (CountdownEvent) -> Void) {
        self.event = event
        self.isNew = isNew
        self.onSave = onSave
        _draft = State(initialValue: EventDraft(event))
    }

    private var canSave: Bool { draft.valid && !loadingPhoto }
    private var existingShare: Bool { !isNew && event.isShared }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    EditorTextField("Title", prompt: "Countdown name", text: $draft.title)
                        .accessibilityIdentifier("editor.title")
                    EditorTextField("Short CarPlay Label", prompt: "Optional", text: $draft.shortLabel)
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .lineLimit(1...6)
                }
                schedule
                reminders
                appearance
                options
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                // Keep the form reachable above the keyboard on landscape phones.
                if verticalSizeClass != .compact { saveBar }
            }
            .navigationTitle(isNew ? "New Countdown" : "Edit Countdown")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save", action: save)
                        .disabled(!canSave)
                        .accessibilityIdentifier("editor.save")
                }
            }
            .task(id: selection) { await loadPhoto() }
            .alert("Couldn’t load photo", isPresented: $photoError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try another image or choose a color for this countdown.")
            }
        }
    }

    private var saveBar: some View {
        Button(action: save) {
            Text(isNew ? "Create Countdown" : "Save Changes")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .tint(Color(hex: "5459E9"))
        .disabled(!canSave)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var schedule: some View {
        Section {
            Toggle("All Day", isOn: $draft.allDay)
            Group {
                DatePicker("Date", selection: $draft.targetDate, displayedComponents: .date)
                if !draft.allDay {
                    DatePicker("Time", selection: $draft.targetDate, displayedComponents: .hourAndMinute)
                }
            }
            .environment(\.calendar, draft.calendar)
            .environment(\.timeZone, draft.calendar.timeZone)
            Picker("Recurrence", selection: $draft.recurrence) {
                Text("One-time").tag("once")
                Text("Weekly").tag("weekly")
                Text("Monthly").tag("monthly")
                Text("Yearly").tag("yearly")
            }
            NavigationLink {
                TimeZoneList(selection: draft.timeZoneID, date: draft.targetDate) { draft.setTimeZone($0) }
            } label: {
                LabeledContent("Time Zone", value: TimeZoneList.label(for: draft.timeZoneID, on: draft.targetDate))
            }
            Picker("Calendar System", selection: $draft.calendarSystem) {
                Text("Gregorian").tag("gregorian")
                Text("Lunar (Chinese)").tag("chinese")
                Text("Hijri (Islamic)").tag("islamic")
                Text("Hindu (Indian)").tag("indian")
            }
            Toggle("Business Days Only", isOn: $draft.businessDaysOnly)
            EditorTextField("Location", prompt: "Place or address", text: $draft.location)
        } footer: {
            if draft.businessDaysOnly { Text("Counts Monday through Friday.") }
        }
    }

    private var reminders: some View {
        Section {
            Toggle("Notifications", isOn: $draft.notificationsEnabled)
            if draft.notificationsEnabled {
                ReminderOffsets(selection: $draft.reminderOffsets)
                Toggle("Time Sensitive", isOn: $draft.timeSensitive)
            }
        } footer: {
            if draft.notificationsEnabled {
                if draft.reminderOffsets.isEmpty {
                    Text("Choose at least one reminder.")
                } else if draft.allDay {
                    Text("All-day reminders arrive at 9 a.m. in the event’s time zone on each selected day.")
                } else {
                    Text("Reminders arrive at the event time on each selected day.")
                }
            }
        }
    }

    private var appearance: some View {
        Section("Background") {
            Picker("Background", selection: $draft.backgroundMode) {
                Text("Auto").tag("auto")
                Text("Color").tag("color")
                Text("Photo").tag("photo")
            }
            .pickerStyle(.segmented)
            if draft.backgroundMode == "color" {
                EventSwatches(selected: $draft.accentHex)
            } else if draft.backgroundMode == "photo" {
                PhotosPicker(selection: $selection, matching: .images) {
                    HStack {
                        Label(draft.photoData == nil ? "Choose Photo" : "Replace Photo", systemImage: "photo")
                        if loadingPhoto {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                if let data = draft.photoData {
                    VStack(spacing: 10) {
                        FocalPhoto(data: data, x: draft.photoFocalX, y: draft.photoFocalY)
                            .frame(height: 144)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        Slider(value: $draft.photoFocalX, in: 0...1) {
                            Text("Horizontal focus")
                        } minimumValueLabel: {
                            Image(systemName: "arrow.left")
                        } maximumValueLabel: {
                            Image(systemName: "arrow.right")
                        }
                        Slider(value: $draft.photoFocalY, in: 0...1) {
                            Text("Vertical focus")
                        } minimumValueLabel: {
                            Image(systemName: "arrow.up")
                        } maximumValueLabel: {
                            Image(systemName: "arrow.down")
                        }
                    }
                    .padding(.vertical, 6)
                }
            } else {
                Text("Colors and artwork match the title, location, and notes.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var options: some View {
        Section {
            Toggle("Lock with \(DeviceLock.methodName)", isOn: $draft.isPrivate)
                .disabled(draft.isShared)
            Toggle("Share with iCloud", isOn: $draft.isShared)
                .disabled(draft.isPrivate || existingShare)
            Toggle("Pin as Hero", isOn: $draft.isPinned)
        } footer: {
            if draft.isPrivate {
                Text("Private events are hidden from widgets and can’t be shared with iCloud.")
            } else if draft.isShared {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Only the title, CarPlay label, date and time, recurrence, calendar, time zone, business day setting, and location are shared.")
                    Text(existingShare
                         ? "To stop sharing, open Manage Sharing in the countdown details."
                         : "Choose who to invite after saving.")
                }
            }
        }
    }

    private func save() {
        guard canSave else { return }
        draft.apply(to: event)
        onSave(event)
        dismiss()
    }

    @MainActor private func loadPhoto() async {
        guard let selection else { return }
        loadingPhoto = true
        defer {
            if self.selection == selection { loadingPhoto = false }
        }
        do {
            let data = try await EventPhotoLoader.photo(from: selection)
            try Task.checkCancellation()
            draft.photoData = data
            draft.photoFocalX = 0.5
            draft.photoFocalY = 0.5
        } catch {
            if !Task.isCancelled { photoError = true }
        }
    }
}

private struct EditorTextField: View {
    let label: String
    let prompt: String
    @Binding var text: String
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ label: String, prompt: String, text: Binding<String>) {
        self.label = label
        self.prompt = prompt
        _text = text
    }

    var body: some View {
        let stacked = typeSize >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            Text(label).layoutPriority(1).accessibilityHidden(true)
            TextField(label, text: $text, prompt: Text(prompt))
                .multilineTextAlignment(stacked ? .leading : .trailing)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .frame(minWidth: 82)
        }
    }
}

private struct ReminderOffsets: View {
    @Binding var selection: Set<Int>
    private let options = [0, 1, 3, 7, 30]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 5),
                            count: typeSize.isAccessibilitySize ? 2 : 5)
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(options, id: \.self) { day in
                let selected = selection.contains(day)
                Button {
                    if selected { selection.remove(day) } else { selection.insert(day) }
                } label: {
                    Text(day == 0 ? "At time" : "\(day)d")
                        .font(.caption.weight(.semibold))
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .background(selected ? Color.accentColor : Color.secondary.opacity(0.13),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day == 0 ? "At event time" : "\(day) day\(day == 1 ? "" : "s") before")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

private struct EventSwatches: View {
    @Binding var selected: String
    private let swatches = [
        ("EC4899", "Pink"), ("E11D48", "Crimson"), ("F97316", "Amber"), ("10B981", "Emerald"),
        ("0891B2", "Ocean"), ("2563EB", "Blue"), ("4F46E5", "Indigo"), ("A855F7", "Purple")
    ]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))]) {
            ForEach(swatches, id: \.0) { hex, name in
                let checked = selected.uppercased() == hex
                Button {
                    selected = hex
                } label: {
                    Circle()
                        .fill(LinearGradient(colors: [Color(hex: hex), Color(hex: "0F172A")],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 36, height: 36)
                        .overlay {
                            if checked { Image(systemName: "checkmark").bold().foregroundStyle(.white) }
                        }
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
                .accessibilityAddTraits(checked ? .isSelected : [])
            }
        }
    }
}

private struct TimeZoneList: View {
    let selection: String
    let date: Date
    let onSelect: (String) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    static func label(for id: String, on date: Date) -> String {
        let timeZone = TimeZone(identifier: id) ?? .current
        let city = (id.split(separator: "/").last.map(String.init) ?? id)
            .replacingOccurrences(of: "_", with: " ")
        let minutes = timeZone.secondsFromGMT(for: date) / 60
        let offset = String(format: "%@%02d:%02d", minutes < 0 ? "−" : "+", abs(minutes) / 60, abs(minutes) % 60)
        return "\(city) (GMT\(offset))"
    }

    var body: some View {
        List {
            if query.isEmpty {
                Section("Device") { zone(TimeZone.current.identifier) }
            }
            Section("Time Zones") {
                ForEach(identifiers, id: \.self) { zone($0) }
            }
        }
        .navigationTitle("Time Zone")
        .searchable(text: $query, prompt: "City or region")
    }

    private var identifiers: [String] {
        let all = Set(TimeZone.knownTimeZoneIdentifiers + [selection, "UTC"])
        return all.filter { query.isEmpty || $0.replacingOccurrences(of: "_", with: " ").localizedCaseInsensitiveContains(query) }
            .sorted()
    }

    private func zone(_ id: String) -> some View {
        Button {
            onSelect(id)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Self.label(for: id, on: date)).foregroundStyle(.primary)
                    Text(id).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if id == selection { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private enum EventPhotoLoader {
    /// Downsample at decode time and omit the source photo's location metadata.
    static func photo(from item: PhotosPickerItem) async throws -> Data {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048
        ]
        guard let data = try await item.loadTransferable(type: Data.self),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.87)
        else { throw CocoaError(.fileReadCorruptFile) }
        return jpeg
    }
}
