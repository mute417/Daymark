import SwiftUI
import MapKit

struct EventDetailView: View {
    let event: CountdownEvent
    let onEdit: () -> Void
    let onArchive: () -> Void
    let onDirections: () -> Void
    let onDelete: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showShareCard = false
    @State private var confirmDeletion = false
    @State private var savingMedia = false
    @State private var saveFailure: String?
    @State private var mediaToSave: [MemoryMedia] = []
    @State private var celebration = 0
    @State private var celebrating = false

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    hero(width: proxy.size.width, inset: proxy.safeAreaInsets.top)
                    VStack(spacing: 16) {
                        if !event.notes.isEmpty || !event.location.isEmpty { notes }
                        if !event.isPrivate {
                            DevicePreviews(event: event)
                        }
                        EventMemoryTimeline(event: event)
                    }
                    .padding(16)
                    .frame(maxWidth: 720)
                    .padding(.bottom, 86)
                }
            }
            .ignoresSafeArea(.container, edges: .top)
        }
        .daymarkCanvas()
        .privacySensitive(event.isPrivate)
        .overlay {
            if celebrating {
                if reduceMotion {
                    Label("Celebrating!", systemImage: "party.popper.fill")
                        .font(.headline)
                        .padding()
                        .background(.regularMaterial, in: Capsule())
                        .allowsHitTesting(false)
                } else {
                    CelebrationBurst().id(celebration)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .sensoryFeedback(.success, trigger: celebration)
        .task(id: celebration) {
            guard celebrating else { return }
            try? await Task.sleep(for: .seconds(2.6))
            if !Task.isCancelled { celebrating = false }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if event.sharedOwner == nil {
                    Button(action: onEdit) { Image(systemName: "pencil") }.tint(.white)
                        .accessibilityLabel("Edit countdown")
                        .accessibilityIdentifier("detail.edit")
                }
                Button(role: .destructive) {
                    mediaToSave = event.isShared ? [] : MemoryMedia.all(for: event)
                    confirmDeletion = true
                } label: {
                    Image(systemName: "trash")
                }
                .tint(.white)
                .accessibilityLabel("Delete countdown")
                .accessibilityIdentifier("detail.delete")
            }
        }
        .disabled(savingMedia)
        .overlay {
            if savingMedia {
                ProgressView("Saving media…").padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .alert(event.isShared ? "Countdown is shared" : "Delete “\(event.title)”?",
               isPresented: $confirmDeletion) {
            if !event.isShared {
                if !mediaToSave.isEmpty {
                    Button("Save Media & Delete") { saveAndDelete() }
                }
                Button("Delete Countdown", role: .destructive, action: onDelete)
                    .accessibilityIdentifier("detail.confirmDelete")
            }
            Button(event.isShared ? "OK" : "Cancel", role: .cancel) {}
        } message: {
            Text(event.isShared
                 ? "Stop sharing or leave this countdown in Settings → Share with iCloud before deleting it."
                 : "This will also delete its memories, photos and videos. This can’t be undone.")
        }
        .alert("Countdown kept", isPresented: Binding(
            get: { saveFailure != nil }, set: { if !$0 { saveFailure = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(saveFailure ?? "") }
        .sheet(isPresented: $showShareCard) {
            EventShareCard(event: event)
        }
    }

    private func saveAndDelete() {
        savingMedia = true
        Task {
            defer { savingMedia = false }
            do {
                try await MemoryMedia.save(mediaToSave)
                if !Task.isCancelled && event.modelContext != nil { onDelete() }
            } catch { saveFailure = error.localizedDescription }
        }
    }

    private func hero(width: CGFloat, inset: CGFloat) -> some View {
        let stacked = width < 330 || typeSize >= .xxLarge
        return VStack(spacing: 26) {
            LiveCountdown(event: event)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: stacked ? 2 : 4),
                      spacing: 14) {
                action("Celebrate", icon: "party.popper.fill") {
                    celebration += 1
                    celebrating = true
                }
                action("Share", icon: "square.and.arrow.up") { showShareCard = true }
                action("Directions", icon: "arrow.triangle.turn.up.right.diamond.fill", perform: onDirections)
                    .disabled(event.location.isEmpty)
                    .opacity(event.location.isEmpty ? 0.45 : 1)
                    .accessibilityIdentifier("detail.directions")
                action(event.isArchived ? "Restore" : "Archive",
                       icon: event.isArchived ? "arrow.uturn.backward" : "archivebox.fill",
                       perform: onArchive)
                    .accessibilityIdentifier(event.isArchived ? "detail.restore" : "detail.archive")
            }
            .frame(maxWidth: 460)
        }
        .padding(.horizontal, 16)
        .padding(.top, inset + 14)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
        .foregroundStyle(.white)
        .background { EventBackdrop(event: event) }
    }

    private func action(_ title: String, icon: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(.white.opacity(0.17), in: Capsule())
                Text(title)
                    .font(.caption.weight(.medium))
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !event.notes.isEmpty {
                Text(event.notes)
                    .textSelection(.enabled)
                    .font(.body)
            }
            if !event.location.isEmpty {
                if !event.notes.isEmpty { Divider() }
                Button(action: onDirections) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let point = event.place.point {
                            Map(initialPosition: .region(point.neighborhood), interactionModes: []) {
                                Marker(event.location, coordinate: point.coordinate).tint(.red)
                            }
                            .id(point)
                            .frame(height: 140)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        }
                        if let address = event.locationAddress, address != event.location {
                            Text(address).font(.subheadline).foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        HStack(spacing: 12) {
                            Label(event.location, systemImage: "mappin.and.ellipse")
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right.square").accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Open \(event.location) in Maps")
                .accessibilityIdentifier("detail.location")
            }
        }
        .detailPanel()
    }

}

extension View {
    func detailPanel() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// One snapshot supplies the same day count and occurrence to the page, preview and exported card.
struct EventReading {
    let value: String
    let unit: String
    let date: String
    let target: Date

    init(_ event: CountdownEvent, at now: Date) {
        target = event.occurrence(at: now)
        let calendar = event.eventCalendar
        let days = event.daysRemaining(at: now)
        let day = "day"
        if calendar.isDate(target, inSameDayAs: now) {
            value = "Today"
            unit = ""
        } else {
            value = String(abs(days))
            unit = day + (abs(days) == 1 ? "" : "s") + (target < now ? " ago" : " left")
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = event.allDay ? .none : .short
        let zone = calendar.timeZone.abbreviation(for: target) ?? calendar.timeZone.identifier
        date = formatter.string(from: target) + (event.allDay ? "" : " \(zone)")
    }
}

private struct LiveCountdown: View {
    let event: CountdownEvent

    var body: some View {
        SwiftUI.TimelineView(.everyMinute) { tick in
            let reading = EventReading(event, at: tick.date)
            let remaining = reading.target.timeIntervalSince(tick.date)
            VStack(spacing: 12) {
                if !event.isArchived && remaining > 0 && remaining <= 86_400 {
                    SwiftUI.TimelineView(.periodic(from: .now, by: 1)) { instant in
                        let seconds = max(0, Int(ceil(reading.target.timeIntervalSince(instant.date))))
                        let clock = String(format: "%02d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
                        readout(value: seconds > 0 ? clock : "Today", unit: seconds > 0 ? "time left" : "")
                    }
                } else {
                    readout(value: reading.value, unit: reading.unit)
                }
                Text("\(event.title) · \(reading.date)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("detail.title")
            }
            .multilineTextAlignment(.center)
            .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
        }
    }

    private func readout(value: String, unit: String) -> some View {
        VStack(spacing: 0) {
            Text(value)
                .font(.system(size: 88, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.32)
                .contentTransition(.numericText())
            if !unit.isEmpty { Text(unit).font(.title2.weight(.semibold)) }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct DevicePreviews: View {
    let event: CountdownEvent

    var body: some View {
        SwiftUI.TimelineView(.everyMinute) { tick in
            let reading = EventReading(event, at: tick.date)
            VStack(spacing: 12) {
                previewRow(label: "CarPlay Preview") {
                    HStack(spacing: 8) {
                        Grid(horizontalSpacing: 5, verticalSpacing: 5) {
                            GridRow {
                                tile("phone.fill", .green)
                                tile("map.fill", .blue)
                                tile("music.note", .pink)
                            }
                            GridRow {
                                tile("message.fill", .green)
                                tile("waveform", .orange)
                                tile("gearshape.fill", .gray)
                            }
                        }
                        miniEvent(reading)
                    }
                    .padding(7)
                    .background(.black, in: RoundedRectangle(cornerRadius: 12))
                }
                Divider()
                previewRow(label: "Apple Watch Preview") {
                    miniEvent(reading)
                        .padding(6)
                        .background(.black, in: RoundedRectangle(cornerRadius: 17))
                        .overlay { RoundedRectangle(cornerRadius: 17).stroke(.gray.opacity(0.7), lineWidth: 2) }
                        .padding(.horizontal, 29)
                }
            }
            .detailPanel()
        }
    }

    private func previewRow<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(label).font(.headline).fixedSize()
                Spacer(minLength: 8)
                content().accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(label).font(.headline)
                content().accessibilityHidden(true)
            }
        }
    }

    private func tile(_ name: String, _ color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 10))
            .foregroundStyle(.white)
            .frame(width: 16, height: 16)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 4))
    }

    private func miniEvent(_ reading: EventReading) -> some View {
        VStack(spacing: 0) {
            Text(reading.value).font(.system(size: 19, weight: .bold, design: .rounded))
            Text(event.shortLabel.isEmpty ? event.title : event.shortLabel)
                .font(.system(size: 8, weight: .semibold))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.68)
        .foregroundStyle(.white)
        .padding(.horizontal, 4)
        .frame(width: 51, height: 45)
        .background(LinearGradient(colors: event.palette, startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

private struct CelebrationBurst: View {
    @State private var start = Date()
    private let colors: [Color] = [.yellow, .mint, .pink, .cyan, .orange, .purple, .white]

    var body: some View {
        SwiftUI.TimelineView(.animation) { tick in
            Canvas { context, size in
                let t = max(0, tick.date.timeIntervalSince(start))
                for i in 0..<90 {
                    // Seed each trajectory by index to keep particles stable between frames.
                    let phase = Double(i) * 2.4
                    let age = t - Double(i % 10) * 0.025
                    guard age >= 0 else { continue }
                    let vx = sin(phase) * (48 + Double(i % 11) * 20)
                    let vy = -90 - abs(cos(phase)) * 265
                    let x = size.width * 0.5 + CGFloat(age * vx + sin(phase + age * 5) * 12)
                    let y = size.height * 0.36 + CGFloat(age * vy + 285 * age * age)
                    var particle = context
                    particle.opacity = max(0, min(1, (2.5 - age) * 2))
                    particle.translateBy(x: x, y: y)
                    particle.rotate(by: .radians(phase + age * 7))
                    particle.fill(Path(CGRect(x: -3, y: -5, width: 6, height: 10)),
                                  with: .color(colors[i % colors.count]))
                }
            }
        }
    }
}
