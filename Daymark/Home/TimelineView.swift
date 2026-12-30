import SwiftUI

private enum TimelineLayout: String, CaseIterable {
    case bar = "Bar", collage = "Collage", grid = "Grid"

    var icon: String {
        switch self {
        case .bar: "list.bullet"
        case .collage: "rectangle.grid.1x2.fill"
        case .grid: "square.grid.2x2.fill"
        }
    }
}

struct HomeTimeline: View {
    let events: [CountdownEvent]
    let unlockedIDs: Set<UUID>
    let highlightedID: UUID?
    @Binding var memories: Bool
    let add: () -> Void
    let action: (CountdownEvent, EventAction) -> Void
    @AppStorage("daymark.layout") private var layout: TimelineLayout = .bar
    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: heightClass == .compact ? 6 : 18) {
                HStack(spacing: 8) {
                    Text(memories ? "Memories" : "Countdowns")
                        .font(.system(size: heightClass == .compact ? 26 : 32, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Menu {
                        Picker("Layout", selection: $layout) {
                            ForEach(TimelineLayout.allCases, id: \.self) { item in
                                Label(item.rawValue, systemImage: item.icon)
                                    .accessibilityIdentifier("layout.\(item.rawValue)")
                                    .tag(item)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: layout.icon)
                            Text(layout.rawValue)
                            Image(systemName: "chevron.down").font(.caption2.bold())
                        }
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .foregroundStyle(Color.primary.opacity(0.8))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.thinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.primary.opacity(0.08)))
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .tint(.primary)
                    .accessibilityLabel("Layout, \(layout.rawValue)")
                    .accessibilityIdentifier("timeline.layout")
                }
                Picker("Timeline", selection: $memories) {
                    Text("Upcoming").tag(false)
                    Text("Memories").tag(true)
                }
                .pickerStyle(.segmented)
            }
            .padding(.horizontal, 16)
            .padding(.top, heightClass == .compact ? 0 : 16)
            .padding(.bottom, heightClass == .compact ? 8 : 16)

            TimelineView(.periodic(from: .now, by: 60)) { tick in
                let items = sorted(at: tick.date)
                ScrollView {
                    if items.isEmpty {
                        empty.padding(.top, heightClass == .compact ? 0 : 36)
                            .padding(.bottom, 86)
                    } else {
                        LazyVStack(spacing: 16) {
                            if layout == .bar {
                                ForEach(items) { item in
                                    card(item, .bar, at: tick.date)
                                }
                            } else {
                                if layout == .collage, let featured = items.first {
                                    card(featured, .hero, at: tick.date)
                                }
                                let tiles = Array(items.dropFirst(layout == .collage ? 1 : 0))
                                ForEach(0..<((tiles.count + 1) / 2), id: \.self) { row in
                                    TileRow {
                                        card(tiles[2 * row], .tile, at: tick.date)
                                        if 2 * row + 1 < tiles.count {
                                            card(tiles[2 * row + 1], .tile, at: tick.date)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 86)
                    }
                }
                .scrollIndicators(.hidden)
                .id("\(memories)-\(layout.rawValue)")
            }
        }
        .frame(maxWidth: 740)
        .frame(maxWidth: .infinity)
        .daymarkCanvas()
        .toolbar(.hidden, for: .navigationBar)
    }

    private func sorted(at now: Date) -> [CountdownEvent] {
        let filtered = events.filter { $0.isArchived == memories }
        return filtered.sorted {
            if !memories && $0.isPinned != $1.isPinned { return $0.isPinned }
            let lhs = $0.occurrence(at: now), rhs = $1.occurrence(at: now)
            if lhs == rhs { return $0.createdAt < $1.createdAt }
            if memories { return lhs > rhs }
            let upcoming = $0.isUpcoming(at: now)
            if upcoming != $1.isUpcoming(at: now) { return upcoming }
            return upcoming ? lhs < rhs : lhs > rhs
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            if memories {
                Label("No memories yet", systemImage: "archivebox")
            } else {
                VStack(spacing: 20) {
                    Image("CalendarMark")
                        .resizable().scaledToFit().frame(width: 84, height: 84)
                        .shadow(color: .black.opacity(0.14), radius: 8, y: 5)
                    Text("Your first countdown")
                }
            }
        } description: {
            Text(memories ? "Archive a countdown to keep its dates and notes here."
                 : "Choose a date to follow, or import one from your calendar.")
        } actions: {
            if !memories {
                Button(action: add) {
                    Label("New Countdown", systemImage: "plus")
                        .font(.headline).padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(Color(hex: "5459E9"))
                .controlSize(.large)
            }
        }
    }

    private func card(_ event: CountdownEvent, _ format: CardFormat, at date: Date) -> some View {
        CountdownCard(event: event, now: date, format: format,
                      locked: event.isPrivate && !unlockedIDs.contains(event.id)) {
            action(event, $0)
        }
        .overlay {
            if event.id == highlightedID {
                RoundedRectangle(cornerRadius: format.radius, style: .continuous)
                    .strokeBorder(.white.opacity(0.74), lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }
}

/// Measure each pair at equal widths and let its taller card determine row
/// height. An unpaired last card still occupies exactly one column.
private struct TileRow: Layout {
    private let gap: CGFloat = 16

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? (subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0) * 2 + gap
        let cell = ProposedViewSize(width: max(0, width - gap) / 2, height: nil)
        let height = subviews.map { $0.sizeThatFits(cell).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = max(0, bounds.width - gap) / 2
        for (column, view) in subviews.enumerated() {
            let x = bounds.minX + CGFloat(column) * (width + gap)
            view.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                       proposal: ProposedViewSize(width: width, height: bounds.height))
        }
    }
}
