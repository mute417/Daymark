import SwiftUI

enum DockTab: String {
    case home = "Home", calendar = "Calendar", imports = "Import", settings = "Settings"
    var symbol: String {
        switch self {
        case .home: "rectangle.stack.fill"
        case .calendar: "calendar"
        case .imports: "square.and.arrow.down"
        case .settings: "gearshape.fill"
        }
    }
}

struct FloatingDock: View {
    let selected: DockTab
    let choose: (DockTab) -> Void
    let add: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            tab(.home)
            tab(.calendar)
            Button(action: add) {
                Image(systemName: "plus").font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(LinearGradient(colors: [Color(hex: "38BDF8"), Color(hex: "4F46E5")],
                                               startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.15)))
                    .shadow(color: .indigo.opacity(0.3), radius: 5, y: 2)
            }
            .accessibilityLabel("New Countdown")
            .accessibilityIdentifier("dock.add")
            .padding(.horizontal, 4)
            tab(.imports)
            tab(.settings)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6)
        .frame(maxWidth: 460)
        .frame(height: 64)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Color(uiColor: .systemBackground).opacity(0.58), in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func tab(_ item: DockTab) -> some View {
        Button { choose(item) } label: {
            VStack(spacing: 4) {
                Image(systemName: item.symbol)
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 22, height: 22)
                Text(item.rawValue)
                    .font(.system(size: 10.5, weight: selected == item ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(selected == item ? Color.primary : Color.secondary)
            .background(.primary.opacity(selected == item ? 0.12 : 0), in: Capsule())
            .contentShape(Capsule())
        }
        .accessibilityAddTraits(selected == item ? .isSelected : [])
        .accessibilityIdentifier("dock.\(item.rawValue.lowercased())")
    }
}
