import SwiftUI
import SwiftData
import PhotosUI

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
                .accessibilityLabel("Add memory").accessibilityIdentifier("memory.add")
            }
            if event.memories.isEmpty {
                Text("Add a note, photo or video to remember this date.")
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
                Text("Only you can see your memories and media.")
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
                    if !entry.text.isEmpty {
                        Text(entry.text).font(.subheadline).lineLimit(4).foregroundStyle(.secondary)
                    }
                    if entry.videoExtension != nil {
                        Label("Video", systemImage: "play.fill").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 2)
                if let data = entry.photoData ?? entry.videoPoster, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 58, height: 58)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            if entry.photoData == nil {
                                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(.white)
                            }
                        }
                }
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
    @State private var photo: Data?
    @State private var video: Data?
    @State private var fileType: String?
    @State private var poster: Data?
    @State private var photoPick: PhotosPickerItem?
    @State private var moviePick: PhotosPickerItem?
    @State private var viewer: MemoryMedia?
    @State private var removal: Removal?
    @State private var errorMessage: String?
    @State private var processing = false

    private enum Removal: String { case photo = "Photo", video = "Video", memory = "Memory" }

    init(event: CountdownEvent, entry: MemoryEntry?) {
        self.event = event
        self.entry = entry
        _date = State(initialValue: entry?.date ?? .now)
        _text = State(initialValue: entry?.text ?? "")
        _photo = State(initialValue: entry?.photoData)
        _video = State(initialValue: entry?.videoData)
        _fileType = State(initialValue: entry?.videoExtension)
        _poster = State(initialValue: entry?.videoPoster)
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var items: [MemoryMedia] {
        MemoryMedia.attachments(photo: photo, video: video, fileType: fileType)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                        .environment(\.calendar, event.eventCalendar)
                        .environment(\.timeZone, event.eventCalendar.timeZone)
                    HStack(alignment: .top) {
                        TextField("What happened?", text: $text, axis: .vertical)
                            .lineLimit(3...10).accessibilityIdentifier("memory.note")
                        NoteImportButton(text: $text)
                    }
                }
                attachments
                if entry != nil {
                    Button("Delete Memory", role: .destructive) { removal = .memory }
                        .accessibilityIdentifier("memory.delete")
                }
            }
            .disabled(processing)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(entry == nil ? "New Memory" : "Edit Memory")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(processing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(processing || (trimmed.isEmpty && photo == nil && video == nil))
                        .accessibilityIdentifier("memory.save")
                }
            }
            .interactiveDismissDisabled(processing)
            .task(id: photoPick) {
                guard let photoPick else { return }
                processing = true
                defer { processing = false; self.photoPick = nil }
                do { photo = try await EventPhotoLoader.photo(from: photoPick) }
                catch { if !Task.isCancelled { errorMessage = error.localizedDescription } }
            }
            .task(id: moviePick) {
                guard let moviePick else { return }
                processing = true
                defer { processing = false; self.moviePick = nil }
                do {
                    guard let movie = try await moviePick.loadTransferable(type: PickedMovie.self) else {
                        throw MemoryMedia.Failure.empty
                    }
                    video = movie.data
                    fileType = movie.fileType
                    poster = movie.poster
                } catch { if !Task.isCancelled { errorMessage = error.localizedDescription } }
            }
            .fullScreenCover(item: $viewer) { MediaViewer(item: $0) }
            .alert("Delete \(removal?.rawValue ?? "item")?",
                   isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                   presenting: removal) { target in
                if !affected(target).isEmpty {
                    Button("Save to Photos & Delete") { remove(target, copy: true) }
                }
                Button("Delete \(target.rawValue)", role: .destructive) { remove(target, copy: false) }
                Button("Cancel", role: .cancel) {}
            } message: { target in
                Text(target == .memory
                     ? "This will delete the memory and its attachments from Daymark."
                     : "This removes the attachment from this memory when you save. Your Photos library is unchanged.")
            }
            .alert("Couldn’t complete the change", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) { Button("OK", role: .cancel) {} } message: { Text(errorMessage ?? "") }
        }
    }

    private var attachments: some View {
        Section {
            if processing { ProgressView("Preparing media…") }
            if let photo { preview(.photo(photo), poster: photo, removal: .photo) }
            PhotosPicker(selection: $photoPick, matching: .images) {
                Label(photo == nil ? "Add Photo" : "Replace Photo", systemImage: "photo")
            }
            .accessibilityIdentifier("memory.photo")
            if let video {
                preview(.video(video, MemoryMedia.fileExtension(fileType)), poster: poster, removal: .video)
            }
            PhotosPicker(selection: $moviePick, matching: .videos) {
                Label(video == nil ? "Add Video" : "Replace Video", systemImage: "video")
            }
            .accessibilityIdentifier("memory.video")
            if !items.isEmpty { SaveMediaButton(items: items) }
        } header: { Text("Photos & Video") } footer: {
            Text("Attach a photo and a video up to 64 MB. Copies stay in Daymark even if you delete the originals from Photos.")
        }
    }

    private func preview(_ item: MemoryMedia, poster: Data?, removal target: Removal) -> some View {
        HStack(spacing: 8) {
            Button { viewer = item } label: {
                ZStack {
                    if let poster, let image = UIImage(data: poster) {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: 100, height: 74).clipped()
                    }
                    if target == .video { Image(systemName: "play.circle.fill").font(.title).foregroundStyle(.white) }
                }
                .frame(width: 100, height: 74).background(.black)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                Text(target == .video ? "Play" : "View")
            }
            Spacer()
            Button(role: .destructive) { removal = target } label: {
                Image(systemName: "trash").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Remove \(target.rawValue)")
        }
        .buttonStyle(.borderless)
    }

    private func affected(_ target: Removal) -> [MemoryMedia] {
        if target == .memory, let entry {
            return MemoryMedia.attachments(photo: entry.photoData, video: entry.videoData, fileType: entry.videoExtension)
        }
        return items.filter { $0.id == target.rawValue }
    }

    private func remove(_ target: Removal, copy: Bool) {
        processing = true
        Task {
            defer { processing = false }
            do {
                if copy { try await MemoryMedia.save(affected(target)) }
                switch target {
                case .photo: photo = nil
                case .video:
                    video = nil
                    poster = nil
                    fileType = nil
                case .memory:
                    guard let entry else { return }
                    event.memories.removeAll { $0.id == entry.id }
                    context.delete(entry)
                    persist()
                }
            } catch { errorMessage = error.localizedDescription }
        }
    }

    private func save() {
        let memory = entry ?? MemoryEntry(date: date, text: trimmed)
        if entry == nil {
            context.insert(memory)
            event.memories.append(memory)
        }
        memory.date = date
        memory.text = trimmed
        memory.photoData = photo
        memory.videoData = video
        memory.videoPoster = poster
        memory.videoExtension = fileType
        persist()
    }

    private func persist() {
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            errorMessage = error.localizedDescription
        }
    }
}
