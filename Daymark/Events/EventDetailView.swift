import SwiftUI
import MapKit

struct EventDetailView: View {
    let event: CountdownEvent
    let onEdit: () -> Void
    let onViewMap: () -> Void
    let onDirections: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showShareCard = false
    @State private var celebration = 0
    @State private var celebrating = false

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    banner(inset: proxy.safeAreaInsets.top)
                    VStack(spacing: 16) {
                        if !event.notes.isEmpty || !event.location.isEmpty { notes }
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
            if event.sharedOwner == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit", action: onEdit)
                        .tint(.white)
                        .accessibilityIdentifier("detail.edit")
                }
            }
        }
        .sheet(isPresented: $showShareCard) {
            EventShareCard(event: event)
        }
    }

    private func banner(inset: CGFloat) -> some View {
        return VStack(spacing: 22) {
            LiveCountdown(event: event)
            HStack(spacing: 12) {
                if event.allowsCelebration == true {
                    Button {
                        celebration += 1
                        celebrating = true
                    } label: { Label("Celebrate", systemImage: "party.popper.fill") }
                }
                Button { showShareCard = true } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("detail.share")
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(.white)
            .controlSize(.large)
        }
        .padding(.horizontal, 16)
        .padding(.top, inset + 14)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
        .foregroundStyle(.white)
        .background { EventBackdrop(event: event) }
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
                VStack(alignment: .leading, spacing: 12) {
                    Label(event.location, systemImage: "mappin.and.ellipse")
                        .font(.headline)
                    if let address = event.locationAddress, address != event.location {
                        Text(address).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let point = event.place.point {
                        Button(action: onViewMap) {
                            Map(initialPosition: .region(point.neighborhood), interactionModes: []) {
                                Marker(event.location, coordinate: point.coordinate).tint(.red)
                            }
                            .id(point)
                            .frame(height: 165)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open map")
                        .accessibilityIdentifier("detail.location")
                    }
                    let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                    row {
                        Button(action: onViewMap) {
                            Label("View", systemImage: "map")
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .accessibilityIdentifier("map.view")
                        Button(action: onDirections) {
                            Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .accessibilityIdentifier("map.directions")
                    }
                    .buttonStyle(.bordered)
                    .font(.subheadline.weight(.semibold))
                }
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
